import boto3
import os
import json
import time

def lambda_handler(event, context):
    print("📥 Event Received:")
    print(json.dumps(event, indent=2))
    
    # Required sanity check to avoid misfires
    if event['detail'].get('LifecycleTransition') != 'autoscaling:EC2_INSTANCE_LAUNCHING':
        print("Skipping event – not a launch transition")
        return

    lifecycle_hook_name = event['detail']['LifecycleHookName']
    asg_name = event['detail']['AutoScalingGroupName']
    instance_id = event['detail']['EC2InstanceId']

    ec2 = boto3.client('ec2')
    autoscaling = boto3.client('autoscaling')

    # Step 1: Get instance metadata
    reservations = ec2.describe_instances(InstanceIds=[instance_id])['Reservations']
    instance = reservations[0]['Instances'][0]
    az = instance['Placement']['AvailabilityZone']
    eni_id = instance['NetworkInterfaces'][0]['NetworkInterfaceId']

    print(f" Found instance in AZ: {az} with ENI: {eni_id}")

    # Step 2: Find EIP tagged for this AZ
    eips = ec2.describe_addresses()['Addresses']
    matching_eip = next(
        (eip for eip in eips if any(tag['Key'] == 'NAT-AZ' and tag['Value'] == az for tag in eip.get('Tags', []))),
        None
    )

    if not matching_eip:
        print(f" No EIP tagged for AZ {az}")
        return

    allocation_id = matching_eip['AllocationId']
    print(f" Matching EIP: {matching_eip['PublicIp']} with Allocation ID: {allocation_id}")

    # Step 3: Associate EIP
    try:
        ec2.associate_address(
            AllocationId=allocation_id,
            NetworkInterfaceId=eni_id,
            AllowReassociation=True
        )
        print(" EIP associated successfully.")
    except Exception as e:
        print(f" Failed to associate EIP: {e}")

    # Step 3.5: Disable Source/Dest Check (important for NAT functionality)
    try:
        ec2.modify_instance_attribute(
            InstanceId=instance_id,
            SourceDestCheck={'Value': False}
        )
        print(" Source/Destination check disabled.")
    except Exception as e:
        print(f" Failed to disable Source/Dest Check: {e}")

    #  step 4: Dynamically find Route Table tagged with NAT-AZ = current AZ
    try:
        rt_response = ec2.describe_route_tables(
            Filters=[
                {"Name": "tag:NAT-AZ", "Values": [az]}
            ]
        )

        if not rt_response['RouteTables']:
            print(f" No route table found with tag NAT-AZ = {az}")
            return

        route_table_id = rt_response['RouteTables'][0]['RouteTableId']
        print(f" Using Route Table: {route_table_id}")
    except Exception as e:
        print(f" Failed to discover route table via NAT-AZ tag: {e}")
        return

    # Step 5: Replace or Create Route
    try:
        route_table = ec2.describe_route_tables(RouteTableIds=[route_table_id])['RouteTables'][0]
        routes = route_table.get('Routes', [])
        default_route = next((r for r in routes if r.get('DestinationCidrBlock') == '0.0.0.0/0'), None)

        if default_route:
            print(" Route exists. Replacing it...")
            ec2.replace_route(
                RouteTableId=route_table_id,
                DestinationCidrBlock="0.0.0.0/0",
                NetworkInterfaceId=eni_id
            )
            print(" Route replaced successfully.")
        else:
            print(" Route doesn't exist. Creating it...")
            ec2.create_route(
                RouteTableId=route_table_id,
                DestinationCidrBlock="0.0.0.0/0",
                NetworkInterfaceId=eni_id
            )
            print("Route created successfully.")
    except Exception as e:
        print(f" Route replacement/creation failed: {e}")

    # Step 6: Complete lifecycle action
    try:
        autoscaling.complete_lifecycle_action(
            LifecycleHookName=lifecycle_hook_name,
            AutoScalingGroupName=asg_name,
            LifecycleActionResult='CONTINUE',
            InstanceId=instance_id
        )
        print(" Lifecycle hook completed.")
    except Exception as e:
        print(f"Failed to complete lifecycle hook: {e}")

    return {"statusCode": 200, "body": "Lambda executed successfully"}
