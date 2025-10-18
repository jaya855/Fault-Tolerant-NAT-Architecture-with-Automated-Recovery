###########################
# Outputs
###########################
output "nat_asg_names" {
  description = "Names of the NAT Auto Scaling Groups per AZ"
  value       = aws_autoscaling_group.nat[*].name
}

output "nat_eips" {
  description = "Map of AZ to allocated NAT Elastic IPs"
  value       = { for az, eip in aws_eip.nat : az => eip.public_ip }
}

output "nat_security_group_id" {
  description = "ID of the NAT instance Security Group"
  value       = aws_security_group.nat_sg.id
}

output "nat_instance_profile_name" {
  description = "IAM instance profile name used by NAT EC2"
  value       = aws_iam_instance_profile.nat_profile.name
}
~
output "nat_role_name" {
  description = "IAM role name used by NAT EC2"
  value       = aws_iam_role.nat_instance_role.name
}

output "nat_lambda_name" {
  description = "Lambda function name triggered by ASG lifecycle events"
  value       = aws_lambda_function.nat_lifecycle_handler.function_name
}
