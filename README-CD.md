# Project 7 - Continuous Deployment

## Project Overview

Project continues [Project 6 that covers CI](README-CI.md) by covering CD, by automatically deploying website to an AWS EC2 instance. When a version tag is pushed GitHub Actions builds the image and pushes it to DockerHub. If workflow runs successfully GitHub webhook sends a signed payload to `webhook` listener on the instance that runs a script that pulls the new `latest` image and replaces running container. Website updates without anyone logging into the server. 

## Tools and their roles

| Tool | Role |
| ---- | ---- |
| GitHub Actions | Builds image and pushes it to DockerHub when a `v*.*.*` tag is pushed |
| DockerHub | Stores `malakhovtsev/ceg3120-cicd` images that instance pulls |
| GitHub webhook | Sends signed `workflow_run` payload to the instance pulls | 
| AWS EC2 | Ubuntu server that runs website container, has Elastic IP and restricted security group |
| Docker | Runs website container on the instance | 
| `refresh.sh` | Script that stops old container, pulls `latest` and starts a new one |
| adnanh's `webhook` | Listens on port 9000, checks signature, trigger rules and runs `refresh.sh` |
| systemd | Runs `webhook` as a service starting on boot |
| Mermaid | Language for the README diagram |

### Diagram
```mermaid
flowchart LR
    subgraph Local["Local machine"]
        A["git tag -a vX.Y.Z<br/>git push origin vX.Y.Z"]
    end

    subgraph GitHub["GitHub"]
        B["GitHub Actions workflow<br/>builds + pushes image"]
        C["Repository webhook<br/>event: workflow_run"]
    end

    subgraph DockerHub["DockerHub"]
        D["malakhovtsev/ceg3120-cicd<br/>tags: latest, X, X.Y"]
    end

    subgraph AWS["AWS EC2 - 34.205.115.48"]
        E["webhook service<br/>:9000/hooks/refresh"]
        F{"Valid signature and<br/>completed + success?"}
        X["Ignored / rejected<br/>container unchanged"]
        G["refresh.sh"]
        H["website container<br/>port 80"]
    end

    A --> B
    B -- push image --> D
    B -- "run requested / in_progress / completed" --> C
    C -- "signed POST payload" --> E
    E --> F
    F -- no --> X
    F -- yes --> G
    D -- "docker pull latest" --> G
    G -- "stop + rm old, run new" --> H
```
> Diagram shows CD process from a new tag to a new container on the server<br><br>
> **Local:** a version tag pushed to GitHub <br><br>
> **GitHub:** Action builds the image and pushed to DockerHub. Repository webhook sends a signed `workflow_run` payload to the instance for each stage of the run<br><br>
> **DockerHub:** stores the new image under `latest`, `major`, and `major.minor` tags<br><br>
> **AWS:** the `webhook` service checks the signature and only acts on `completed` + `success` runs. Then `refresh.sh` pulls the new `latest` image and replaces the running container.

### What is not working

Everything in the project is working as intended

## Part 1 - Script a Refresh

### EC2 Instance details

| Setting | Value |
| ------- | ----- |
| AMI | Ubuntu Server 24.04 LTS (x86_64), `ami-0b9493369813fed42`|
| AMI Name | ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-20261129 |
| Instance Type | t2.medium (2 CPU, 4 GB RAM) |
| Volume | 30 GB `gp3` |
| Region | `us-east-1` |
| AZ | `us-east-1c` |
| Elastic-IP | `34.205.115.48` |

**Recommended Volume size** is chosen based on the requirements for OS, Docker storing old images (per tag), 30 GB seems like a safe volume without going too far.

#### Security Group Configuration

| Port | Protocol | Source | Description | 
| ---- | -------- | ------ | ----------- |
| 22 | TCP | `184.57.177.67/32` | SSH from Home IP |
| 22 | TCP | `130.108.0.0/16` | SSH from Wright State |
| 80 | TCP | `0.0.0.0/0` | Making website publicly reachable on the web |
| 9000 | TCP | `184.57.177.67/32` | Testing webhook listener from home with `curl` |
| 9000 | TCP | `192.30.252.0/22`, `185.199.108.0/22`, `140.82.112.0/20`, `143.55.64.0/20`, `9.234.106.48/28`, `9.234.98.160/28`, `9.234.98.176/28` | [GitHub webhook ranges](https://api.github.com/meta) |

**Security Group justification:** Each rule only opens the bare minimum connection options for the tasks required, SSH limited to home IP and WSU, port 9000 only accepts GitHub's webhook listener and Home (for testing), port 80 open for everybody for seeing the actual website through HTTP.

![EC2 Instance running](images/ec2-instance-running.png)
> `MALAKHOVTSEV-CD` instance running as `t2.medium` with Elastic IP `34.205.115.48` attached

![EC2 Inbound rules 1](images/ec2-inbound-rules.png)
![EC2 Inbound rules 2](images/ec2-inbound-rules-2.png)
> Security inbound rules: SSH from Home and WSU, HTTP from anywhere, port 9000 from Home and GitHub webhook ranges

### Docker Setup on EC2 Instance

1. Install dependencies (ca-ceritificates, curl, needed to download Docker's GPG key) and add Docker's apt repository:
```bash
sudo apt-get update
sudo apt-get install -y ca-certificates curl
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu noble stable" | sudo tee /etc/apt/sources.list.d/docker.list
```

2. Install Docker:
```bash
sudo apt-get update
sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
```

3. Start Docker on boot, allow `ubuntu` user to run it without sudo for **automation**:
```bash
sudo systemctl enable --now docker
sudo usermod -aG docker ubuntu
```

4. Confirm Docker is installed and can run containers:
```bash
docker --version # prints the installed version
docker run hello-world # pulls a test container that prints "Hello from Docker!". If you see it, Docker can run containers
docker ps # works without sudo
```
![Docker installed on the Instance](images/ec2-instance-docker-running.png)
> Docker running on the instance, visible version, tested with a default `hello-world` repository. `docker ps` without sudo working

### Tests on EC2 Instance

1. Pull image from DockerHub:
```bash
docker pull malakhovtsev/ceg3120-cicd:latest
```

2. Run a container from the image:
```bash
docker run -it --rm -p 80:80 malakhovtsev/ceg3120-cicd:latest # for testing, -it runs it interactively
docker run -d --name website -p 80:80 malakhovtsev/ceg3120-cicd:latest # after testing so does not capture the terminal
```
> **Recommendation:** after testing, use `-d` to have control over terminal, since `-it` ties the container to the terminal, and stops once you press Ctrl+C or close the terminal which will close the website.

3. Check the container is serving the website:
- `docker ps` shows the container is `Up` with `0.0.0.0:80 -> 80/tcp`

    ![Docker ps on the instance](images/ec2-docker-ps.png)
    > Container running from DockerHub Image with port 80 mapped to the host

- `curl localhost` returns website's HTML

- `http://34.205.115.48` elastic ip on HTTP in a browser shows the website

    ![Website in the browser](images/ec2-docker-instance-browser.png)
    > Website served at Elastic IP 34.205.115.48 in the browser

### Script: Container Application Refresh
[deployment/refresh.sh](deployment/refresh.sh) replaces the running website container with the `latest` image:

1. Stops and removes the old `website` container
2. Pulls `malakhovtsev/ceg3120-cicd:latest` from DockerHub
3. Runs a new container detached (`-d`) with `--restart unless-stopped`, comes back when Docker starts after reboots

**Testing:**
```bash
docker ps # shows currently running containers
~/deployment/refresh.sh # run the script
docker ps # needs to show new container ID running latest image on 0.0.0.0:80->80/tcp
```
![Refresh script before and after](images/cd-refresh-script.png)
> Container having different ID after running the script, running the `latest` image from DockerHub

**Restart behavior:**

![EC2 Restart Policy](images/ec2-restart-policy.png)
> Docker restart policy is `unless-stopped` meaning it will run after reboot

![EC 2 Restart](images/ec2-restart.png)
> Website running after reboot (uptime shows only 1 minute)

## Part 2 - Listen

### Configuring `webhook` listener on EC2 Instance

1. Install [adnanh's `webhook`](https://github.com/adnanh/webhook):
```bash
sudo apt-get install -y webhook
```

**Verify** with `webhook -version`, which prints the version of webhook installed.

**Definition file:** [deployment/hooks.json](deployment/hooks.json) defines one hook which runs `~/deployment/refresh.sh` script when all rules below are met:
1. `payload-hmac-sha256`: the `X-Hub-Signature-256` header matches an HMAC of the payload made with shared secret, meaning it came from GitHub.
2. `action` is `completed`, which means the workflow run has been finished.
3. `workflow_run.conclusion` is `success`, meaning the run succeeded, new image on DockerHub is ready to pull.

**Verify** the definition file loaded with
```bash
webhook -hooks ~/deployment/hooks.json -verbose
```
Should say something like:
- Found 1 hook in file
- loaded: refresh
- serving hooks on http://0.0.0.0:9000/hooks/{id}

![Hook loaded](images/webhook-hook-loaded.png)
> `webhook` loaded with `refresh` from `~/deployment/hooks.json` and listening on port 9000

**Verify `webhook` is receiving payloads triggers it**

Using `journalctl` can reveal if it is receiving the payloads with
```bash
journalctl -u webhook -f
```
Should show the output:
```
incoming HTTP POST request
refresh got matched
executing /home/ubuntu/deployment/refresh.sh
# Some script output
```

One more verification is `docker ps` will show `website` container created with **new container ID** and **CREATED** shows *seconds ago*.

### Configuring `webhook` service on EC2 Instance

**Service file:** [deployment/webhook.service](deployment/webhook.service)
- `After=network-online.target docker.service` starts after Docker and network are running
- `User=ubuntu` runs as `ubuntu` under the `docker` group to avoid using `sudo`
- `ExecStart=` runs `webhook` with `hooks.json` + logging
- `Restart=on-failure` restarts `webhook` if crushes
- `WantedBy=multi-user.target` starts on every boot

**Enable and Start**
```bash
sudo cp ~/deployment/webhook.service /etc/systemd/system/webhook.service
sudo systemctl daemon-reload
sudo systemctl enable --now webhook
```

**Verify** service is capturing payloads and triggering the script
- `systemctl status webhook` shows `active (running)` and `enabled`.
- `journalctl -u webhook -f` shows each incoming payload and the `refresh.sh` script output
- `docker ps` shows the new container

![Webhook status after reboot](images/webhook-service-status.png)
> After EC2 Instance reboot, webhook is `enabled`, `active (running)` and loaded `refresh` hook by itself

## Part 3 - Send a Payload

### Configuring GitHub webhook

**Setting GitHub to send payloads**
1. Settings -> Webhooks -> Add Webhook
2. **Payload URL:** http://34.205.115.48:9000/hooks/refresh (Elastic IP, webhook port, hook ID)
3. **Content type:** `application/json`
4. **Secret:** same shared secret used in [hooks.json](deployment/hooks.json)
5. **Events:** "Let me select individual events" -> only **Workflow runs**

### Chosen event is `workflow_run`

GitHub Actions workflow `requested` -> `in_progress` -> `completed`

Hook **only** triggers on `action: completed` and `conclusion: success`, when Action finished pushing new image to DockerHub. `push` was considered, but it fires as soon as tag is pushed when Action is still building, meaning `refresh.sh` would pull old version of `latest` image.

### Verifying successful delivery

In webhook's `Recent Deliveries`: 
- the `workflow_run.completed` delivery shows **Response 200**
- body: `Refreshing website container`
- `journalctl -u webhook` shows request from GitHub IP running `refresh.sh`

![GitHub delivery](images/github-webhook-delivery.png)
> The `workflow_run.completed` delivery got `200`

![webhook log for the delivery](images/jounralctl-webhook-delivery.png)
> Same delivery `webhook` log -> ran `refresh.sh` -> pulled new image -> started container

### End-to-end

![Before](images/e2e-before.png)
> Before: container serving website 1.1.0

![After](images/e2e-after.png)
> After: container with new ID started by `webhook` serving website v1.2.0

### Only triggers for GitHub validation

- Security group only allows port 9000 from GitHub's IP ranges
- `payload-hmac-sha256` rule rejects any request not signed with shared secret
- Negative test: a request with a fake signature:
```bash
curl -i -X POST http://34.205.115.48:9000/hooks/refresh \
-H "Content-Type: application/json" \
-H "X-Hub-Signature-256: sha256=fakesignature" \
-d '{"action":"completed","workflow_run":{"conclusion":"success"}}'
```

It is rejected as intended, `refresh.sh` does not run, `docker ps` shows the same container id:

![Fake signature response](images/webhook-fakesignature-test.png)
> Request with fake signature is rejected with `Error occurred while evaluating hook rules`

![Fake signature log](images/webhook-fakesignature-log.png)
> Log shows `invalid payload signatures`, no script run, container ID not changed

### GitHub Webhooks vs DockerHub Webhooks
| | GitHub webhook | DockerHub webhook |
| - | - | - |
| What/when sends payload | Repository events with `workflow_run` when action that builds and pushed the image completes | Image pushed to DockerHub repository at the end of action's push step |
| How reciever verifies sender | HMAC-SHA256 signature in `X-Hub-Signature-256` using a shared secret + limited to GitHub IP ranges | Only URL secret|
| Which I'd use | **This, Safe**, payloads can be verified | **Not This, Less Safe**, anyone with URL can trigger a deploy since its unsigned|

# Resources

- [Docker Docs: Install Docker Engine on Ubuntu](https://docs.docker.com/engine/install/ubuntu/): adding Docker's apt repository and installing docker-ce on the instance
- [Docker Docs: Linux post-installation steps](https://docs.docker.com/engine/install/linux-postinstall/): adding ubuntu to the docker group to run Docker without sudo
- [Docker Docs: docker container run](https://docs.docker.com/reference/cli/docker/container/run/): the `-it`, `-d`, `--name`, `-p` and `--restart` flags used in testing and in refresh.sh
- [httpd Docker image](https://hub.docker.com/_/httpd): base image of the website container running on the instance, that serves on the port 80
- [docker/metadata-action](https://github.com/docker/metadata-action): the latest, major and major.minor tags created by the Project 6 workflow, `refresh.sh` pulls latest
- [Semantic Versioning](https://semver.org/): choosing v1.2.0 for the end-to-end deployment test
- [adnanh's webhook](https://github.com/adnanh/webhook): the listener installed on the instance
- [webhook/Hook Rules](https://github.com/adnanh/webhook/blob/master/docs/Hook-Rules.md): the and, value and payload-hmac-sha256 trigger rules in `hooks.json`
- [Creating a Linux service with systemd by Benjamin Morel](https://medium.com/@benmorel/creating-a-linux-service-with-systemd-611b5c8b91d6): article on how to build systemd process for Linux service
- [GitHub Docs: Creating webhooks](https://docs.github.com/en/webhooks/using-webhooks/creating-webhooks): adding the repository webhook
- [GitHub Docs: Webhook events and payloads](https://docs.github.com/en/webhooks/webhook-events-and-payloads): choosing `workflow_run` and the action / `workflow_run.conclusion` fields used in the trigger rules
- [GitHub Docs: Validating webhook deliveries](https://docs.github.com/en/webhooks/using-webhooks/validating-webhook-deliveries): how the `X-Hub-Signature-256` HMAC signature works with the shared secret
- [GitHub Docs: Viewing webhook deliveries](https://docs.github.com/en/webhooks/testing-and-troubleshooting-webhooks/viewing-webhook-deliveries): checking Recent Deliveries and response bodies
- [Docker Docs: DockerHub webhooks](https://docs.docker.com/docker-hub/repos/manage/webhooks/): comparing DockerHub webhooks with GitHub webhooks
- [Mermaid flowchart syntax](https://mermaid.js.org/syntax/flowchart.html): building the CD diagram