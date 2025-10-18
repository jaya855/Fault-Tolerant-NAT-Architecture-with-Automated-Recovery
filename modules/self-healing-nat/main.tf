###########################
# EIP per AZ with tagging
###########################
resource "aws_eip" "nat" {
  for_each = toset(var.azs)
  
  tags = merge(
    var.tags,
    {
      Name   = "${var.name}-nat-eip-${each.key}"
      NAT-AZ = each.key
    }
  )
}

##################################
# tagging route tables with NAT-AZ
##################################
resource "aws_ec2_tag" "private_route_table_tags" {
  for_each = var.private_route_table_ids

  resource_id = each.value
  key         = "NAT-AZ"
  value       = each.key
}


########################
# IAM Policy for NAT EC2
########################
resource "aws_iam_policy" "nat_instance_policy" {
  name   = "${var.name}-EC2NATControlPolicy"
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect = "Allow",
        Action = [
          "ec2:DescribeInstances",
          "ec2:DescribeRouteTables",
          "ec2:CreateRoute",
          "ec2:ReplaceRoute",
          "ec2:AssociateAddress",
          "autoscaling:CompleteLifecycleAction"
        ],
        Resource = "*"
      }
    ]
  })
}

####################
# IAM Role + Profile
####################
resource "aws_iam_role" "nat_instance_role" {
  name = "${var.name}-nat-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17",
    Statement = [{
      Effect = "Allow",
      Principal = { Service = "ec2.amazonaws.com" },
      Action    = "sts:AssumeRole"
    }]
  })

  tags = var.tags
}


######################################
# Attach Inline Policy to NAT EC2 Role
######################################

resource "aws_iam_role_policy_attachment" "nat_instance_policy_attachment" {
  role       = aws_iam_role.nat_instance_role.name
  policy_arn = aws_iam_policy.nat_instance_policy.arn
}


#########################################
# Create IAM Instance Profile for NAT EC2
#########################################

resource "aws_iam_instance_profile" "nat_profile" {
  name = "${var.name}-nat-profile"
  role = aws_iam_role.nat_instance_role.name
}


#####################
# IAM Role for Lambda
#####################
resource "aws_iam_role" "nat_lambda_execution_role" {
  name = "${var.name}-nat-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect = "Allow",
        Principal = {
          Service = "lambda.amazonaws.com"
        },
        Action = "sts:AssumeRole"
      }
    ]
  })

  tags = var.tags
}


#######################
# IAM Policy for Lambda
#######################
resource "aws_iam_role_policy" "nat_lambda_policy" {
  name = "${var.name}-nat-lambda-policy"
  role = aws_iam_role.nat_lambda_execution_role.id

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Sid    = "AllowNATAutomation",
        Effect = "Allow",
        Action = [
          "ec2:DescribeInstances",
          "ec2:DescribeNetworkInterfaces",
          "ec2:DescribeAddresses",
          "ec2:DescribeRouteTables",
          "ec2:AssociateAddress",
          "ec2:ReplaceRoute",
          "ec2:CreateRoute",
          "ec2:ModifyInstanceAttribute"
        ],
        Resource = "*"
      },
      {
        Sid    = "AllowASGLifecycleComplete",
        Effect = "Allow",
        Action = [
          "autoscaling:CompleteLifecycleAction"
        ],
        Resource = "*"
      },
      {
        Sid    = "AllowLambdaLogging",
        Effect = "Allow",
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ],
        Resource = "*"
      }
    ]
  })
}


################
# Security Group
################
resource "aws_security_group" "nat_sg" {
  name        = "${var.name}-nat-sg"
  description = "Security group for NAT instance"
  vpc_id      = var.vpc_id

  dynamic "ingress" {
    for_each = var.allowed_inbound_sg_ids
    content {
      from_port       = 0
      to_port         = 0
      protocol        = "-1"
      security_groups = [ingress.value]
      description     = "Allow all traffic from SG ${ingress.value}"
    }
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.tags, { Name = "${var.name}-nat-sg" })
}

#################
# Launch Template
#################
resource "aws_launch_template" "nat" {
  name_prefix   = "${var.name}-nat-lt-"
  image_id      = var.nat_ami_id
  instance_type = var.instance_type

  user_data = base64encode(<<EOF
#!/bin/bash
IFACE=$(ip route | awk '/default/ {print $5}')
iptables -t nat -A POSTROUTING -o "$IFACE" -s ${var.masquerade_cidr} -j MASQUERADE
EOF
  )

  network_interfaces {
    associate_public_ip_address = false
    delete_on_termination       = true
    security_groups             = [aws_security_group.nat_sg.id]
  }

  iam_instance_profile {
    name = aws_iam_instance_profile.nat_profile.name
  }

  tag_specifications {
    resource_type = "instance"
    tags = merge(var.tags, { Name = "${var.name}-nat-instance" })
  }
}

#################################
# Auto Scaling Group (One per AZ)
#################################
resource "aws_autoscaling_group" "nat" {
  name                      = "${var.name}-nat-asg"
  max_size                  = 2
  min_size                  = 2
  desired_capacity          = 2

  vpc_zone_identifier       = var.public_subnet_ids  # 👈 Give both subnets here

  launch_template {
    id      = aws_launch_template.nat.id
    version = "$Latest"
  }

  tag {
    key                 = "Name"
    value               = "${var.name}-nat-instance"
    propagate_at_launch = true
  }

  health_check_type         = "EC2"
  health_check_grace_period = 300

  force_delete              = false
  wait_for_capacity_timeout = "0"

  lifecycle {
    create_before_destroy = true
  }

  depends_on = [aws_launch_template.nat]
}


#############################
# Auto Scaling Lifecycle Hook
#############################
resource "aws_autoscaling_lifecycle_hook" "nat_launch_hook" {
  name                   = "nat-launch-hook"
  autoscaling_group_name = aws_autoscaling_group.nat.name

  lifecycle_transition   = "autoscaling:EC2_INSTANCE_LAUNCHING"
  default_result         = "CONTINUE"
  heartbeat_timeout      = 300
}


#################################
# CloudWatch Log Group for Lambda
#################################
resource "aws_cloudwatch_log_group" "nat_lambda_logs" {
  name              = "/aws/lambda/${aws_lambda_function.nat_lifecycle_handler.function_name}"
  retention_in_days = 7  # Set to your desired retention: 1, 3, 5, 7, 14, 30, etc.
  tags              = var.tags

  # Ensure log group is created before Lambda
  depends_on = [aws_lambda_function.nat_lifecycle_handler]
}


###########################
# Lambda Function (Python)
###########################
resource "aws_lambda_function" "nat_lifecycle_handler" {
  filename         = "${path.module}/lambda/nat-lifecycle-handler.zip"
  function_name    = "${var.name}-nat-lifecycle-handler"
  handler          = "nat-lifecycle-handler.lambda_handler"
  runtime          = "python3.11"
  timeout          = 60
  role             = aws_iam_role.nat_lambda_execution_role.arn
  source_code_hash = filebase64sha256("${path.module}/lambda/nat-lifecycle-handler.zip")


  environment {
    variables = {
      PRIVATE_RT_MAP = jsonencode(var.private_route_table_ids)
    }
  }

  tags = var.tags
}


###########################
# EventBridge Rule + Target
###########################
resource "aws_cloudwatch_event_rule" "nat_terminate_rule" {
  name        = "nat-terminate-lifecycle"
  description = "Trigger Lambda on NAT ASG termination"

  event_pattern = jsonencode({
    source       = ["aws.autoscaling"],
    "detail-type": ["EC2 Instance-launch Lifecycle Action"],

    detail       = {
       AutoScalingGroupName = [aws_autoscaling_group.nat.name]
    }
  })
}


###############################
# EventBridge Target for Lambda
###############################
resource "aws_cloudwatch_event_target" "nat_lifecycle_target" {
  rule      = aws_cloudwatch_event_rule.nat_terminate_rule.name
  target_id = "nat-lifecycle-lambda"
  arn       = aws_lambda_function.nat_lifecycle_handler.arn
}

###################################
# Lambda Permission for EventBridge
###################################
resource "aws_lambda_permission" "allow_eventbridge" {
  statement_id  = "AllowExecutionFromEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.nat_lifecycle_handler.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.nat_terminate_rule.arn

  depends_on = [
    aws_cloudwatch_event_rule.nat_terminate_rule,
    aws_lambda_function.nat_lifecycle_handler
  ]
}


