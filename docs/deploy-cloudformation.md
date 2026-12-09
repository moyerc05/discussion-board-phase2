# Deploy with CloudFormation (CLI)

This document explains how to launch the discussion board with **AWS CloudFormation** and the **AWS CLI**. One stack creates the Secrets Manager secret, the RDS MySQL instance, and the EC2 instance. Deleting the stack deletes all three.


## Prerequisites

You need the **AWS CLI** installed and configured with current AWS Academy Learner Lab credentials in the `[default]` profile.


## One-Time Setup

The file `deploy/userdata.sh` is used in the deployment process, and you must change one line before you deploy.

* Open `deploy/userdata.sh` in Cursor or `nano`.
* Near the top of the file you will find the line:

  ```
  REPO_URL="https://github.com/YOUR_GITHUB_USERNAME/discussion-board-phase2.git"
  ```

* Change `YOUR_GITHUB_USERNAME` to your GitHub username.
* Commit this change to the git repo, and push it back to your GitHub account.

  ```
  git add deploy/userdata.sh
  git commit -m "set github account"
  git push origin main
  ```


If the `git push` command fails, check the url of `origin` and make sure it points at your fork of the repo.

```
git remote -v
```


## Create the stack

`deploy/cloudformation.yaml` creates:

* A Secrets Manager secret with a generated RDS master password
* An RDS MySQL instance named through the stack, with database `discussion_board`
* A web security group that allows SSH, HTTP, and HTTPS
* A database security group that allows MySQL only from the web security group
* One EC2 instance with the `LabInstanceProfile` instance profile


The instance is created after RDS is available. From the root of your clone:

```bash
aws cloudformation create-stack \
  --stack-name discussion-board-rds \
  --template-body file://deploy/cloudformation.yaml \
  --parameters ParameterKey=GitHubUsername,ParameterValue=YOUR_GITHUB_USERNAME
```

Replace `YOUR_GITHUB_USERNAME` with your GitHub username.

Wait until the stack finishes creating (RDS often takes several minutes):

```bash
aws cloudformation wait stack-create-complete \
  --stack-name discussion-board-rds
```

User data installs the app, creates tables, and starts Gunicorn. Gunicorn loads the password from Secrets Manager with `LabInstanceProfile`. It does not store the password in user data.


## After the instance stack is complete

Read the public IP from the stack output:

```bash
aws cloudformation describe-stacks \
  --stack-name discussion-board-rds \
  --query 'Stacks[0].Outputs' \
  --output table
```

**CREATE_COMPLETE does not mean the app is ready.** User data still installs packages, clones the repo, creates tables, and starts Gunicorn. Wait a few minutes, then:

```bash
curl -s http://PUBLIC_IP/health
```

A 200 means Gunicorn can reach RDS. SSH with your Academy key and check `/var/log/cloud-init-output.log` if something failed.

If you use an Elastic IP, **associate it** with this instance in the EC2 console (or with the CLI) after the instance exists, then use that address instead of the ephemeral public IP.


## Delete the stack

When you are done:

```bash
aws cloudformation delete-stack --stack-name discussion-board-rds
aws cloudformation wait stack-delete-complete \
  --stack-name discussion-board-rds
```

Deleting this stack removes the instance, the security groups, the secret, and the RDS instance, including the rows stored in it. It does not release an Elastic IP you associated by hand.
