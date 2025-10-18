###########################
# Input Variables
###########################
variable "name" {
  description = "Base name prefix for all resources"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID where NAT instances will be created"
  type        = string
}

variable "masquerade_cidr" {
  description = "CIDR block to use in iptables MASQUERADE rule"
  type        = string
}


variable "azs" {
  description = "List of Availability Zones"
  type        = list(string)
}

variable "public_subnet_ids" {
  description = "List of public subnet IDs, one per AZ"
  type        = list(string)
}

variable "private_route_table_ids" {
  description = "Mapping of AZ to corresponding private route table IDs"
  type        = map(string)
}

variable "nat_ami_id" {
  description = "AMI ID for the NAT instance"
  type        = string
}

variable "instance_type" {
  description = "EC2 instance type for NAT instance"
  type        = string
  default     = "t2.small"
}

variable "tags" {
  description = "Common resource tags"
  type        = map(string)
}

variable "allowed_inbound_sg_ids" {
  description = "Security group IDs allowed to initiate traffic to the NAT instance (e.g., private instance SGs)"
  type        = list(string)
  default     = []
}





