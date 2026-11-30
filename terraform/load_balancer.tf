# Optional Application Load Balancer (ELB) in front of the server: enable_load_balancer = true.
#
# Visitors use the load balancer's fixed DNS name instead of the server's IP. It checks the
# server every 15 seconds and only sends traffic while the storefront answers. With more
# servers it would spread the traffic over all of them.
#
# Every resource here uses count = 0 or 1, so with the switch off nothing is created.

locals {
  lb_count = var.enable_load_balancer ? 1 : 0
}

# AWS requires a load balancer to span at least two availability zones, so it gets a second
# public subnet next to the server's (same route table: internet access through the gateway).
resource "aws_subnet" "public_b" {
  count                   = local.lb_count
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.20.2.0/24"
  availability_zone       = data.aws_availability_zones.available.names[1]
  map_public_ip_on_launch = true

  tags = { Name = "${var.project}-public-b" }
}

resource "aws_route_table_association" "public_b" {
  count          = local.lb_count
  subnet_id      = aws_subnet.public_b[0].id
  route_table_id = aws_route_table.public.id
}

# The load balancer accepts HTTP from everyone and may only talk to the VPC.
resource "aws_security_group" "lb" {
  count       = local.lb_count
  name        = "${var.project}-lb"
  description = "Load balancer: HTTP from everyone"
  vpc_id      = aws_vpc.main.id

  tags = { Name = "${var.project}-lb" }
}

resource "aws_vpc_security_group_ingress_rule" "lb_http" {
  count             = local.lb_count
  security_group_id = aws_security_group.lb[0].id
  description       = "HTTP from the internet"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_egress_rule" "lb_to_vpc" {
  count             = local.lb_count
  security_group_id = aws_security_group.lb[0].id
  description       = "Forward requests and health checks to the server"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = aws_vpc.main.cidr_block
}

resource "aws_lb" "app" {
  count              = local.lb_count
  name               = "${var.project}-lb"
  load_balancer_type = "application"
  internal           = false
  security_groups    = [aws_security_group.lb[0].id]
  subnets            = [aws_subnet.public.id, aws_subnet.public_b[0].id]

  tags = { Name = "${var.project}-lb" }
}

# The group of servers behind the load balancer and how their health is checked.
resource "aws_lb_target_group" "app" {
  count    = local.lb_count
  name     = "${var.project}-app"
  port     = 80
  protocol = "HTTP"
  vpc_id   = aws_vpc.main.id

  health_check {
    path                = "/"
    matcher             = "200"
    interval            = 15
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }

  # Finish requests in flight for 30 s (not the default 5 min) when a server is removed.
  deregistration_delay = 30
}

resource "aws_lb_target_group_attachment" "app" {
  count            = local.lb_count
  target_group_arn = aws_lb_target_group.app[0].arn
  target_id        = aws_instance.app.id
  port             = 80
}

resource "aws_lb_listener" "http" {
  count             = local.lb_count
  load_balancer_arn = aws_lb.app[0].arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app[0].arn
  }
}
