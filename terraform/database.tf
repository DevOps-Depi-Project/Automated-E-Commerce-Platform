# Optional managed PostgreSQL (Amazon RDS): enable_database = true.
#
# AWS runs the database, patches it and takes a daily backup, and the data survives even if
# the server is destroyed and recreated. With the switch on, Terraform passes the address
# and password to Ansible (ansible/inventory/hosts.ini) and the services of the Docker
# Compose deployment use RDS instead of the PostgreSQL container on the server.
# Each service still creates its own schema and tables on start-up, so RDS starts empty.
#
# Every resource here uses count = 0 or 1, so with the switch off nothing is created.

locals {
  db_count = var.enable_database ? 1 : 0
}

# Two private subnets in two availability zones (RDS requires two). They have no route to
# the internet: the database can be reached only from inside the VPC.
resource "aws_subnet" "private" {
  count             = var.enable_database ? 2 : 0
  vpc_id            = aws_vpc.main.id
  cidr_block        = ["10.20.11.0/24", "10.20.12.0/24"][count.index]
  availability_zone = data.aws_availability_zones.available.names[count.index]

  tags = { Name = "${var.project}-private-${count.index}" }
}

resource "aws_db_subnet_group" "main" {
  count      = local.db_count
  name       = "${var.project}-db"
  subnet_ids = aws_subnet.private[*].id

  tags = { Name = "${var.project}-db" }
}

# Only the application server may open a connection to the database.
resource "aws_security_group" "db" {
  count       = local.db_count
  name        = "${var.project}-db"
  description = "PostgreSQL from the application server only"
  vpc_id      = aws_vpc.main.id

  tags = { Name = "${var.project}-db" }
}

resource "aws_vpc_security_group_ingress_rule" "db_from_app" {
  count                        = local.db_count
  security_group_id            = aws_security_group.db[0].id
  description                  = "PostgreSQL from the application server"
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  referenced_security_group_id = aws_security_group.app.id
}

# Letters and digits only, so the password can be used inside a connection URL as it is.
# It is stored in the Terraform state, which is why the state lives encrypted in S3.
resource "random_password" "db" {
  count   = local.db_count
  length  = 32
  special = false
}

resource "aws_db_instance" "main" {
  count          = local.db_count
  identifier     = "${var.project}-db"
  engine         = "postgres"
  engine_version = "16" # same major version as the postgres:16 container
  instance_class = var.db_instance_class

  allocated_storage = 20
  storage_type      = "gp2"
  storage_encrypted = true

  db_name  = "ecommerce"
  username = "ecommerce"
  password = random_password.db[0].result

  db_subnet_group_name   = aws_db_subnet_group.main[0].name
  vpc_security_group_ids = [aws_security_group.db[0].id]
  publicly_accessible    = false
  multi_az               = false

  # One daily automatic backup kept for a day (the free plan limit).
  backup_retention_period = 1

  # Course setting: "terraform destroy" deletes the database without a final snapshot.
  # In production keep a final snapshot and turn deletion protection on.
  skip_final_snapshot = true
  deletion_protection = false
  apply_immediately   = true

  tags = { Name = "${var.project}-db" }
}
