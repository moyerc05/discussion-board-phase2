#!/bin/bash
# EC2 user-data script to install the application and start gunicorn.
# RDS is created by CloudFormation.
# MYSQL_HOST and MYSQL_SECRET_ARN are supplied by CloudFormation.
#
# Cloud-init runs this script once as root on first boot.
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

# Directory where the application will be downloaded and installed.
APP_DIR=/home/ec2-user/discussion-board-phase2

# Database name and username used by the application.
DB_NAME="discussion_board"
DB_USER="discussion_app"

# CloudFormation supplies these environment variables before running
# this script. Stop deployment if either variable is missing or empty.
: "${MYSQL_HOST:?MYSQL_HOST must be set (RDS endpoint)}"
: "${MYSQL_SECRET_ARN:?MYSQL_SECRET_ARN must be set}"

# Install Python 3.12 for running the application and Git for downloading
# the application source code from GitHub.
sudo yum install -y python3.12 git

# Clone the repo into the application directory.
git clone -b discussion-board-rds "$REPO_URL" "$APP_DIR"

# Change into the application directory so subsequent commands
# operate on the downloaded project.
cd "$APP_DIR"

# Install Python dependencies and the project package
python3.12 -m venv .venv
.venv/bin/pip install --upgrade pip
.venv/bin/pip install -r requirements.txt
.venv/bin/pip install -e .

# Create the .env file containing the database connection settings.
#
# The RDS endpoint and Secrets Manager ARN come from CloudFormation.
# The database password is NOT stored in this file. The application
# retrieves it from Secrets Manager when it needs to connect to MySQL.
cat > .env <<ENV
MYSQL_HOST=${MYSQL_HOST}
MYSQL_PORT=3306
MYSQL_DATABASE=${DB_NAME}
MYSQL_USER=${DB_USER}
MYSQL_SECRET_ARN=${MYSQL_SECRET_ARN}
ENV

# Change ownership of the entire application directory to ec2-user.
# This allows the application to access its files when running under
# the ec2-user account.
chown -R ec2-user:ec2-user "$APP_DIR"

# Restrict access to the environment file so only its owner can read
# or modify the database configuration.
chmod 600 .env

# Wait for RDS, then create application tables (RDS starts with an empty database).
.venv/bin/python scripts/wait_for_mysql.py --timeout 180
.venv/bin/python scripts/create_table.py

# Copy the systemd service configuration into the system service directory.
# This tells Linux how to run the discussion board application using Gunicorn.
sudo cp deploy/discussion.service /etc/systemd/system/

# Reload systemd so it recognizes the newly installed service configuration.
sudo systemctl daemon-reload

# Enable the service so it automatically starts when the EC2 instance boots.
sudo systemctl enable --now discussion.service
