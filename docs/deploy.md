# Deploy with CloudFormation (CLI)

This document explains how to launch the discussion board application with **AWS CloudFormation** and the **AWS CLI**. The pages stay in the S3 bucket you create yourself. The template does not create that bucket.

One stack creates the RDS MySQL database, database secret, security groups, DB subnet group, launch template, application load balancer, and Auto Scaling group. The Auto Scaling group manages the EC2 instances running the application.

Deleting the stack deletes the database and its data, secret, load balancer, Auto Scaling group, and instances.

## Prerequisites

You need the **AWS CLI** installed and configured with current AWS Academy Learner Lab credentials in the `[default]` profile.

The commands below use region `us-east-1`.

You also need:

- Your GitHub fork of `discussion-board-phase2`.
- The EC2 key pair `vockey`.
- The AWS Academy `LabInstanceProfile`, with permission to retrieve secrets using `secretsmanager:GetSecretValue`.

## One-time setup

The file `deploy/userdata.sh` is executed whenever an EC2 instance launches.

Open `deploy/userdata.sh` and check the `REPO_URL` near the top:

```bash
REPO_URL="https://github.com/YOUR_GITHUB_USERNAME/discussion-board-phase2.git"
```

Make sure this URL points to your GitHub fork. If it does not, replace the username with your GitHub username.

Commit and push any changes to the `main` branch:

```bash
git add deploy/userdata.sh
git commit -m "configure application deployment"
git push origin main
```

The CloudFormation template downloads `deploy/userdata.sh` directly from the `main` branch of your GitHub repository. Therefore, make sure all deployment changes have been pushed before creating the stack.

If the `git push` command fails, check the URL of `origin`:

```bash
git remote -v
```

## Create the stack

`deploy/cloudformation.yaml` creates:

- **Secrets Manager secret** containing the generated password for the `discussion_app` database user.
- **RDS MySQL database** named `discussion_board`, using a `db.t3.micro` instance.
- **DB subnet group** using the default subnets in `us-east-1a` and `us-east-1b`.
- **Security group `discussion-board-balancer-sg`**, allowing public HTTP traffic on port 80.
- **Security group `discussion-board-instance-sg`**, allowing SSH on port 22 and HTTP on port 80 from the load balancer.
- **Security group `discussion-board-db-sg`**, allowing MySQL traffic on port 3306 only from the application instances.
- **Launch template `discussion-board-launch-template`**, using `t3.micro`, key `vockey`, and `LabInstanceProfile`.
- **Target group `discussion-board-target-group`**, using the `/health` endpoint to check instance health.
- **Application load balancer `discussion-board-load-balancer`**, located in the two selected subnets and forwarding HTTP port 80 to the target group.
- **Auto Scaling group `discussion-board-auto-scaling`**, with a minimum of 1 instance, desired capacity of 1, and maximum of 3 instances.
- **CPU scaling policy**, targeting average CPU utilization of 50%.

The instances retrieve the RDS endpoint and Secrets Manager ARN from CloudFormation through environment variables. The database password is not stored in user data or the `.env` file. Each instance retrieves it from Secrets Manager using `LabInstanceProfile`.

From the root of your repository, look up the default VPC and default subnet in each Availability Zone:

```bash
VPC_ID=$(aws ec2 describe-vpcs \
  --region us-east-1 \
  --filters Name=is-default,Values=true \
  --query 'Vpcs[0].VpcId' \
  --output text)

SUBNET_A=$(aws ec2 describe-subnets \
  --region us-east-1 \
  --filters Name=default-for-az,Values=true Name=availability-zone,Values=us-east-1a \
  --query 'Subnets[0].SubnetId' \
  --output text)

SUBNET_B=$(aws ec2 describe-subnets \
  --region us-east-1 \
  --filters Name=default-for-az,Values=true Name=availability-zone,Values=us-east-1b \
  --query 'Subnets[0].SubnetId' \
  --output text)
```

Create the stack. Replace `YOUR_GITHUB_USERNAME` with your GitHub username:

```bash
aws cloudformation create-stack \
  --region us-east-1 \
  --stack-name discussion-board-alb \
  --template-body file://deploy/cloudformation.yaml \
  --parameters \
    ParameterKey=GitHubUsername,ParameterValue=YOUR_GITHUB_USERNAME \
    ParameterKey=VpcId,ParameterValue="$VPC_ID" \
    ParameterKey=SubnetIdA,ParameterValue="$SUBNET_A" \
    ParameterKey=SubnetIdB,ParameterValue="$SUBNET_B"
```

Wait until the stack finishes creating:

```bash
aws cloudformation wait stack-create-complete \
  --region us-east-1 \
  --stack-name discussion-board-alb
```

If the stack creation fails, inspect the events to find the resource that caused the failure:

```bash
aws cloudformation describe-stack-events \
  --region us-east-1 \
  --stack-name discussion-board-alb \
  --query 'StackEvents[].[LogicalResourceId,ResourceStatus,ResourceStatusReason]' \
  --output table
```

## After the stack is complete

Read the load balancer DNS name and other outputs:

```bash
aws cloudformation describe-stacks \
  --region us-east-1 \
  --stack-name discussion-board-alb \
  --query 'Stacks[0].Outputs' \
  --output table
```

Find the `LoadBalancerDNSName` output. The load balancer provides the public address for the application.

**CREATE_COMPLETE does not mean the application is ready.** The EC2 instances still need to install packages, clone the repository, configure the database connection, create the database tables, and start Gunicorn.

Wait a few minutes, then test the health endpoint:

```bash
curl -i http://LOAD_BALANCER_DNS_NAME/health
```

A successful HTTP 200 response means Gunicorn can reach the RDS database.

Open `http://` followed by the load balancer DNS name in a browser to access the discussion board.

If something fails, check the following:

1. Open the EC2 console and select the Auto Scaling group `discussion-board-auto-scaling`.
2. Open its **Instance management** tab to find the running instances.
3. Connect to an instance using SSH and inspect `/var/log/cloud-init-output.log` for user-data errors.
4. Check the target group's **Targets** tab to see whether the instances are healthy.

The `/health` endpoint is used by the load balancer to determine whether an instance is healthy. An instance that fails its health checks may eventually be replaced by the Auto Scaling group.

## Create the Website Bucket

The frontend files are stored in an S3 bucket, which hosts the static website separately from the Flask API.

Choose a globally unique bucket name. For example:

```
BUCKET_NAME=discussion-board-static-yourusername
```

Replace yourusername with your GitHub username or another unique identifier. S3 bucket names must be globally unique across AWS.

Create the bucket:

```
aws s3api create-bucket \
    --bucket "$BUCKET_NAME" \
    --region us-east-1
```

### Allow public access

The website needs to allow visitors to read its files. Disable the bucket-level Block Public Access settings:

```
aws s3api put-public-access-block \
    --bucket "$BUCKET_NAME" \
    --region us-east-1 \
    --public-access-block-configuration "BlockPublicAcls=false,IgnorePublicAcls=false,BlockPublicPolicy=false,RestrictPublicBuckets=false"
```

These settings allow the bucket policy below to grant public read access.

### Enable static website hosting

Configure the bucket to host a static website, using index.html as the starting page:

```
aws s3 website s3://"$BUCKET_NAME"/ \
    --index-document index.html
```

### Add the bucket policy

Create a bucket policy that allows everyone (*) to read objects:

```
aws s3api put-bucket-policy \
    --bucket "$BUCKET_NAME" \
    --region us-east-1 \
    --policy "{
        \"Version\": \"2012-10-17\",
        \"Statement\": [
            {
                \"Sid\": \"PublicReadGetObject\",
                \"Effect\": \"Allow\",
                \"Principal\": \"*\",
                \"Action\": \"s3:GetObject\",
                \"Resource\": \"arn:aws:s3:::$BUCKET_NAME/*\"
            }
        ]
    }"
```

The bucket is now configured for static website hosting.

## Deploy the frontend pages

The Flask API does not serve the frontend pages. The HTML, CSS, and JavaScript files are stored in the ui/ directory and uploaded to the S3 website bucket.

Before uploading the files, configure the frontend to communicate with the API.

Open ui/config.js and replace YOUR_DNS_NAME with the load balancer DNS name from the CloudFormation stack output:

```
const DEPLOY_URL = "http://YOUR_DNS_NAME";
```

Keep http:// in place.

DEPLOY_URL tells the frontend where to send API requests when the application is accessed through the S3 website. The S3 bucket serves the frontend files, while the load balancer forwards API requests to the Flask application.

From the project root, upload the frontend files:

```
aws s3 sync ui/ s3://<bucket name> --region us-east-1 --delete
```

Replace `<bucket name>` with the name of your S3 bucket.

The --delete option removes files from the bucket that no longer exist in the local ui/ directory, keeping the uploaded website synchronized with your local files.

After uploading, open the S3 bucket's static website endpoint in your browser to access the discussion board.

Whenever you change a frontend file, run the same aws s3 sync command again. You do not need to recreate the CloudFormation stack or restart the API just to update the frontend.

## Delete the stack

When you are done, delete the stack:

```bash
aws cloudformation delete-stack \
  --region us-east-1 \
  --stack-name discussion-board-alb

aws cloudformation wait stack-delete-complete \
  --region us-east-1 \
  --stack-name discussion-board-alb
```

Deleting this stack removes:

- The Auto Scaling group and its EC2 instances.
- The application load balancer and target group.
- The launch template.
- The CPU scaling policy.
- All three security groups.
- The RDS DB subnet group.
- The RDS MySQL database.
- The Secrets Manager secret.

## Delete the S3 bucket

The S3 bucket is not managed by the CloudFormation stack, so deleting the stack does not remove it.

If you also want to delete the website bucket, run this command:

```
aws s3 rb s3://<bucket name> --force --region us-east-1
```

Replace `<bucket name>` with your S3 bucket name.

The --force option removes the objects in the bucket before deleting the bucket itself. This permanently deletes the website files stored in that bucket.