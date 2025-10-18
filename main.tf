module "self_healing_nat" {
  source = "./modules/self-healing-nat"

  name                   = "test-nat"
  vpc_id                 = "vpc-089bd76f28fa47e8a"
  azs                    = ["us-west-1b", "us-west-1c"]
  public_subnet_ids      = ["subnet-06d7d54c09b27a8d3", "subnet-0c24d69082fe1978b"]
  private_route_table_ids = {
    "us-west-1b" = "rtb-048fed3c38497659d",
    "us-west-1c" = "rtb-0a61b778eabdb0f0f"
  }
  nat_ami_id             = "ami-0ab686f2a451e631b"
  instance_type          = "t2.small"
  allowed_inbound_sg_ids = ["sg-00364275bb2292aca"]
  tags = {
    Environment = "dev"
    Project     = "NAT-PoC"
  }
  masquerade_cidr    = "10.0.0.0/16"
  
}


# for dynamic values to pass the module 

# module "self_healing_nat" {
#   source = "./modules/self-healing-nat"

#   name                   = local.project_name
#   vpc_id                 = module.vpc.vpc_id
#   azs                    = local.azs
#   public_subnet_ids      = module.vpc.public_subnets
# }
# #   private_route_table_ids = {
# #     "us-west-1b" = "rtb-048fed3c38497659d",
# #     "us-west-1c" = "rtb-0a61b778eabdb0f0f"
# #   }

#   private_route_table_ids = zipmap(local.azs, module.vpc.private_route_table_ids)
#   nat_ami_id             = "ami-06031e2c49c278c8f" # Amazon Linux 2 AMI (64-bit (x86))
#   instance_type          = "t2.small"
#   allowed_inbound_sg_ids = ["sg-00364275bb2292aca"]
#   tags = {
#     Environment = "dev"
#     Project     = "NAT-PoC"
#   }
#   masquerade_cidr    = module.vpc.vpc_cidr_block
  
  
# }

