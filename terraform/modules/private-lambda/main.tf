# Dedicated to a single function and account. No peering or inbound access.
terraform {
  required_version = ">= 1.17.0, < 1.18.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.70.0, < 7.0.0"
    }
  }
}

resource "aws_vpc" "runtime" {
  cidr_block           = var.cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = var.name }
  lifecycle {
    precondition {
      condition     = var.region == "ap-southeast-2"
      error_message = "This topology was reviewed for Sydney only."
    }
  }
}
resource "aws_default_security_group" "closed" {
  vpc_id = aws_vpc.runtime.id
}
resource "aws_flow_log" "runtime" {
  vpc_id               = aws_vpc.runtime.id
  traffic_type         = "ALL"
  log_destination_type = "s3"
  log_destination      = "arn:aws:s3:::lz-access-${var.account}-${var.region}/vpc-flow/${var.name}/"
}
resource "aws_internet_gateway" "edge" {
  vpc_id = aws_vpc.runtime.id
}
resource "aws_subnet" "edge" {
  vpc_id                  = aws_vpc.runtime.id
  cidr_block              = cidrsubnet(var.cidr, 2, 0)
  availability_zone_id    = var.zone_ids[0]
  map_public_ip_on_launch = false
}
resource "aws_route_table" "edge" {
  vpc_id = aws_vpc.runtime.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.edge.id
  }
}
resource "aws_route_table_association" "edge" {
  subnet_id      = aws_subnet.edge.id
  route_table_id = aws_route_table.edge.id
}
resource "aws_eip" "nat" { domain = "vpc" }
resource "aws_nat_gateway" "egress" {
  subnet_id     = aws_subnet.edge.id
  allocation_id = aws_eip.nat.id
  depends_on    = [aws_route_table_association.edge]
}
resource "aws_subnet" "private" {
  count                   = 2
  vpc_id                  = aws_vpc.runtime.id
  availability_zone_id    = var.zone_ids[count.index]
  cidr_block              = cidrsubnet(var.cidr, 2, count.index + 1)
  map_public_ip_on_launch = false
}
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.runtime.id
  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.egress.id
  }
}
resource "aws_route_table_association" "private" {
  count          = 2
  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private.id
}
resource "aws_security_group" "runtime" {
  name_prefix = "${var.name}-"
  description = "Outbound HTTPS from the scheduled function"
  vpc_id      = aws_vpc.runtime.id
  egress {
    description = "TLS to AWS, GitHub and HCP via the NAT gateway"
    protocol    = "tcp"
    from_port   = 443
    to_port     = 443
    cidr_blocks = ["0.0.0.0/0"]
  }
  lifecycle { create_before_destroy = true }
}

# Lambda needs ENI permissions. Deny these APIs to code inside the function.
resource "aws_iam_role_policy" "interfaces" {
  role = var.role
  name = "lambda-managed-interfaces"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Action    = ["ec2:DescribeNetworkInterfaces", "ec2:DescribeSubnets"]
        Resource  = "*"
        Condition = { StringEquals = { "aws:RequestedRegion" = var.region } }
      },
      {
        Effect   = "Allow"
        Action   = ["ec2:CreateNetworkInterface"]
        Resource = concat(aws_subnet.private[*].arn, [aws_security_group.runtime.arn, "arn:aws:ec2:${var.region}:${var.account}:network-interface/*"])
      },
      {
        Effect   = "Allow"
        Action   = ["ec2:DeleteNetworkInterface", "ec2:AssignPrivateIpAddresses", "ec2:UnassignPrivateIpAddresses"]
        Resource = "arn:aws:ec2:${var.region}:${var.account}:network-interface/*"
      },
      {
        Effect    = "Deny"
        Action    = ["ec2:CreateNetworkInterface", "ec2:DeleteNetworkInterface", "ec2:AssignPrivateIpAddresses", "ec2:UnassignPrivateIpAddresses", "ec2:DescribeNetworkInterfaces", "ec2:DescribeSubnets"]
        Resource  = "*"
        Condition = { ArnEquals = { "lambda:SourceFunctionArn" = "arn:aws:lambda:${var.region}:${var.account}:function:${var.name}" } }
      }
    ]
  })
}
