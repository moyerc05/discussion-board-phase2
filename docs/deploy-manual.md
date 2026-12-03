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

* Secret type: **Other type of secret**
* Key/value: `username` = `admin`, and a generated `password`
* Name the secret (for example `discussion-board/rds`)

Copy the secret **ARN**. The instance role reads this ARN at runtime. Do not paste the password into user data.

### Security groups

Create two security groups in the default VPC:

* **Web** (`discussion-board-web`): inbound SSH (22), HTTP (80), and HTTPS (443) from `0.0.0.0/0`
* **Database** (`discussion-board-db`): inbound MySQL (3306) **only from the web security group**

### RDS

In the RDS console, choose **Create database**.

* Engine: **MySQL**
* Template: **Free tier** (or `db.t3.micro`)
* DB instance identifier: `discussion-board-db`
* Master username: `admin`
* Master password: the same password stored in the secret
* Initial database name: `discussion_board`
* Public access: **No**
* VPC security group: the **database** security group (not the web group)
* Disable deletion protection so you can tear it down in the lab

Wait until the instance status is **Available**. Copy the endpoint hostname. Launch the EC2 instance after RDS is available.


## Launch the instance

`deploy/userdata.sh` does the following:

* Install Python and git
* Clone the repo
* Create the virtualenv
* Write `.env` with the RDS host and secret ARN (not the password)
* Create the application tables
* Start Gunicorn


In the EC2 console, choose **Launch instance**. Configure it as follows:

* Name: `Discussion board`
* AMI: Amazon Linux 2023 (the user-data script expects this OS)
* Instance type: `t3.micro`
* Key pair: `vockey` (or a key pair you can use to SSH)
* Network: the same VPC as RDS, with a public subnet and a public IPv4 address
* Security group: attach the **web** group
* IAM instance profile: `LabInstanceProfile`. Confirm it grants `secretsmanager:GetSecretValue` for the secret ARN created above; the app uses this role to read the password.

Under **Advanced details**, paste the contents of deploy/userdata.sh into User data.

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
