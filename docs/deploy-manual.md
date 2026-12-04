# Deploy manually

This document explains how to create the RDS database and launch the instance from the AWS console. Create the database and secret before you launch the instance.


## One-Time Setup

The file `deploy/userdata.sh` is used in the deployment process, and you must change one line before you deploy.

* Open `deploy/userdata.sh` in Cursor or `nano`.
* Near the top of the file you will find the line:

  ```
  REPO_URL="https://github.com/YOUR_GITHUB_USERNAME/discussion-board-phase2.git"
  ```

* Change `YOUR_GITHUB_USERNAME` to your GitHub username (this fork already uses `moyerc05`).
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


## Create the secret and RDS instance

The app connects to MySQL in `us-east-1`. In the console, set the region to **US East (N. Virginia)** before you create resources.

### Secrets Manager

In the Secrets Manager console, choose **Store a new secret**.

* Under Secret type, select Other type of secret.
* Under Key/value pairs, select the key/value entry option.
* Enter the following two key/value pairs. Use the Secret Key field for the key and the Secret value field for its corresponding value:
**First entry:**
Secret Key: `username`
Secret value: `discussion_app`
**Second entry:**
Click Add row (or the + button) to create another entry.
Secret Key: `password`
Secret value: Your generated password
* Click Next.
* Under Secret name, enter: `discussion-board/rds`
* Continue through the remaining configuration screens, leaving optional settings at their defaults. 
* Click Store to create the secret.
* Once the secret has been created, open it and copy its Secret ARN. Save this ARN because the EC2 instance role will use it to retrieve the database credentials at runtime. Do not paste the password into user data.

### Security groups

Create two security groups in the default VPC:

* Open the EC2 Console.
* In the left navigation menu, select Network & Security → Security Groups.
* Click Create security group.
* Enter the following information:
  * Security group name: discussion-board-web
  * Description: Allows web traffic and SSH access to the EC2 instance.
  * VPC: Select your default VPC.
* Under Inbound rules, click Add rule and create the following three rules:
**Rule 1 – SSH**
  * Type: SSH
  * Port range: 22
  * Source type: Anywhere-IPv4
  * Source: 0.0.0.0/0
**Rule 2 – HTTP**
  * Type: HTTP
  * Port range: 80
  * Source type: Anywhere-IPv4
  * Source: 0.0.0.0/0
**Rule 3 – HTTPS**
  * Type: HTTPS
  * Port range: 443
  * Source type: Anywhere-IPv4
  * Source: 0.0.0.0/0
* Click Create security group.
* Create the Database Security Group:
  * Security group name: discussion-board-db
  * Description: Allows MySQL connections from the web security group.
  * VPC: Select the same default VPC used for the Web security group.
* Under Inbound rules, click Add rule and configure the following:
  * Type: MySQL/Aurora
  * Protocol: TCP
  * Port range: 3306
  * Source type: Custom
  * Source: Select your previously created discussion-board-web security group.
* Click Create security group.

### RDS

In the RDS console, choose **Create database**.

* Engine: **MySQL**
* Template: **Free tier**
* DB instance identifier: `discussion-board-db`
* Master username: `discussion_app`
* Master password: the same password stored in the secret
* Initial database name: `discussion_board`
* Public access: **No**
* VPC security group: the **database** security group (not the web group)

Wait until the instance status is **Available**. Copy the endpoint hostname. Launch the EC2 instance after RDS is available.


## Launch the instance

`deploy/userdata.sh` does the following:

* Install Python and git
* Clone the repo
* Create the virtual environment
* Write `.env` with the RDS host and secret ARN
* Create the application tables
* Start Gunicorn


In the EC2 console, choose **Launch instance**. Configure it as follows:

* Name: `Discussion board`
* AMI: Amazon Linux 2023 (the user-data script expects this OS)
* Instance type: `t3.micro`
* Key pair: `vockey`
* Network: the same VPC as RDS
* Security group: attach the **web** group
* IAM instance profile: `LabInstanceProfile`.

Under **Advanced details**, paste the contents of deploy/userdata.sh into User data. In the following block, replace the placeholders with the actual values you saved earlier:
```
MYSQL_HOST="YOUR_RDS_ENDPOINT"
MYSQL_SECRET_ARN="YOUR_SECRET_ARN"
```

Choose **Launch instance**. This can take several minutes. Wait for the EC2 status checks to pass before testing the app.

Associate your Elastic IP with this instance so your DNS name reaches it.


## Debugging

The Cloud-init process writes the userdata output to `/var/log/cloud-init-output.log`. If the app does not start, SSH to the instance and read that file.


## Other useful commands on the EC2 instance

- `systemctl status discussion` — see the status of the Gunicorn process
- `curl -s http://localhost/health` — call `/health`. A 200 means the web server is running and it can reach RDS
- `sudo systemctl restart discussion` — restart the web process after a config or code change
- `sudo journalctl -u discussion -f` — follow the discussion (gunicorn) logs
- `sudo tail -n 100 /var/log/cloud-init-output.log` — inspect first-boot user-data output
