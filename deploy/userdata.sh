#!/bin/bash
# EC2 user-data script to install the application and start gunicorn.
# RDS already exists. This script does not create the database instance.
# MYSQL_HOST and MYSQL_SECRET_ARN must be set in the environment (CloudFormation
# UserData exports them before running this script).
#
# When you launch an instance, paste this file into the User data field
# after setting MYSQL_HOST and MYSQL_SECRET_ARN. Cloud-init runs it once
# as root on first boot.
#
# All output is saved to /var/log/cloud-init-output.log.

# Exit on error, undefined variable, or failure in a pipeline.
set -euo pipefail

##############################################################################
##############################################################################
# CHANGE REPO_URL BELOW: REPLACE YOUR_GITHUB_USERNAME WITH YOUR GITHUB
# USERNAME. DO NOT CHANGE THE REPOSITORY NAME (discussion-board-phase2).
##############################################################################
##############################################################################
REPO_URL="https://github.com/moyerc05/discussion-board-phase2.git"

APP_DIR=/home/ec2-user/discussion-board-phase2
DB_NAME="discussion_board"
DB_USER="discussion_app"
# RDS and Secrets Manager configuration
MYSQL_HOST="${MYSQL_HOST:-YOUR_RDS_ENDPOINT}"
MYSQL_SECRET_ARN="${MYSQL_SECRET_ARN:-YOUR_SECRET_ARN}"

: "${MYSQL_HOST:?MYSQL_HOST must be set (RDS endpoint)}"
: "${MYSQL_SECRET_ARN:?MYSQL_SECRET_ARN must be set}"

sudo yum install -y python3.12 git

git clone -b discussion-board-rds "$REPO_URL" "$APP_DIR"
cd "$APP_DIR"

# Install Python dependencies and the project package
python3.12 -m venv .venv
.venv/bin/pip install --upgrade pip
.venv/bin/pip install -r requirements.txt
.venv/bin/pip install -e .

# Host, user, and secret ARN only — the password is loaded in code from
# Secrets Manager. This script runs as root; the app runs as ec2-user.
cat > .env <<ENV
MYSQL_HOST=${MYSQL_HOST}
MYSQL_PORT=3306
MYSQL_DATABASE=${DB_NAME}
MYSQL_USER=${DB_USER}
MYSQL_SECRET_ARN=${MYSQL_SECRET_ARN}
ENV

chown ec2-user:ec2-user .env
chmod 600 .env

chown -R ec2-user:ec2-user "$APP_DIR"

# Wait for RDS, then create application tables (RDS starts with an empty database).
.venv/bin/python scripts/wait_for_mysql.py --timeout 180
.venv/bin/python scripts/create_table.py

sudo cp deploy/discussion.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now discussion.service
