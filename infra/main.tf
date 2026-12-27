terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

}

provider "aws" {
  region = "eu-central-1" # Frankfurt
}

# Ask AWS for the newest Amazon Linux 2023 image, instead of hard-coding an ID
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

locals {
  domain = "${var.sub_domain}.${var.root_domain}"
}

resource "aws_instance" "hello" {
  ami           = data.aws_ssm_parameter.al2023.value
  instance_type = "t3.small"

  user_data = templatefile("${path.module}/user-data.sh", {
    domain   = local.domain
    email    = var.email
    repo_url = var.repo_url
  })
  user_data_replace_on_change = true
  tags = {
    Name = "terraform-hello"
  }

  primary_network_interface {
    network_interface_id = aws_network_interface.app.id
  }

  # user_data, tags as before
  iam_instance_profile = aws_iam_instance_profile.server.name
  depends_on           = [aws_eip.app, aws_route53_record.www, aws_iam_role_policy.server] 
}


data "aws_route53_zone" "main" {
  name = var.root_domain # your existing hosted zone
}


resource "aws_route53_record" "www" {
  zone_id = data.aws_route53_zone.main.zone_id
  name    = local.domain
  type    = "A"
  ttl     = 300
  records = [aws_eip.app.public_ip]
}

resource "aws_eip" "app" {
  domain            = "vpc"
  network_interface = aws_network_interface.app.id
  # tags + lifecycle as before
}

output "public_ip" {
  value = aws_eip.app.public_ip
}

data "aws_vpc" "default" {
  default = true
}

data "aws_subnet" "default" {
  availability_zone = "eu-central-1a"
  default_for_az    = true
}

resource "aws_security_group" "app" {
  vpc_id = data.aws_vpc.default.id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    from_port   = 8443
    to_port     = 8443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }



  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_network_interface" "app" {
  subnet_id       = data.aws_subnet.default.id
  security_groups = [aws_security_group.app.id]
}

data "aws_caller_identity" "current" {}

resource "aws_iam_role" "server" {
  name = "doppelkopf-server"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy" "server" {
  role = aws_iam_role.server.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "ssm:GetParameter"
      Resource = "arn:aws:ssm:eu-central-1:${data.aws_caller_identity.current.account_id}:parameter/doppelkopf/*"
    }]
  })
}

resource "aws_iam_instance_profile" "server" {
  name = "doppelkopf-server"
  role = aws_iam_role.server.name
}

