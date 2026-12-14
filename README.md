# DevSecOps CI/CD Pipeline on AWS

From `git push` to a running app, with security checks on the way.

A Jenkins pipeline builds a Spring Boot app, checks the code with **SonarQube**, scans the container image with **Trivy**, stores it in a private **Nexus** registry, and deploys it to **Kubernetes (kind)**. The AWS servers are created with **Terraform**.

![Pipeline](docs/images/pipeline.png)

## Result

| What | Result |
|---|---|
| Pipeline | Jenkins job runs 6 stages. Last run passed in **1 min 16 s** |
| Security gate | Trivy: **0 HIGH / 0 CRITICAL** on the final image |
| Code quality | SonarQube Quality Gate: **Passed** |
| Deployment | 2 pods running on kind, exposed on **NodePort 30080** |
| Infrastructure | 4 AWS servers created from code |

![App](docs/images/app.png)

## Architecture

```mermaid
flowchart LR
  Dev[Developer] -->|git push| GH[GitHub]
  GH --> J[Jenkins]
  J --> S1[1 Checkout]
  S1 --> S2[2 SonarQube scan]
  S2 --> S3[3 Maven + Docker build]
  S3 --> S4{4 Trivy scan}
  S4 -->|clean| S5[5 Push to Nexus]
  S4 -->|HIGH / CRITICAL found| X[Build fails]
  S5 --> S6[6 Deploy to kind]
  S6 --> App[App on :30080]
```

![Servers](docs/images/infra.png)

| Server | Runs | Ports |
|---|---|---|
| `jenkins` | Jenkins, Docker, Trivy, kubectl, JDK 17 | 8080 |
| `tools` | Nexus (UI + Docker registry), SonarQube | 8081, 8082, 9000 |
| `k8s-host` | Docker + kind cluster (the app runs here) | 6443, 30080 |
| `monitoring` | Prometheus, Grafana (optional, work in progress) | 9090, 3000 |

## Tools and why

| Tool | Why |
|---|---|
| Terraform | Servers and firewall as code. Build and destroy with one command |
| Jenkins | Runs the pipeline stages in order and stops on failure |
| SonarQube | Finds bugs and code smells before release |
| Trivy | Blocks images that have HIGH or CRITICAL vulnerabilities |
| Nexus | Private Docker registry for the app image |
| Docker | Packs the app into an image |
| kind | A real Kubernetes cluster inside Docker, cheap to run |

## Repository layout

```
boardgame-app/            Spring Boot app, pom.xml, Dockerfile
k8s/                      Jenkinsfile, deployment.yaml, service.yaml
terraform/                AWS servers and security group
sonar-project.properties  SonarQube project settings
```

## Build it, stage by stage

**You need:** an AWS account with the CLI configured, Terraform, and Git. Replace `<TOOLS_PRIVATE_IP>` and `<K8S_HOST_PRIVATE_IP>` with the private IPs from `terraform output private_ips`.

### 0. Servers (Terraform, from your laptop)

```bash
aws ec2 create-key-pair --key-name devops-key --query 'KeyMaterial' --output text > devops-key.pem
chmod 400 devops-key.pem
cd terraform                      # edit terraform.tfvars: my_ip_cidr = "<your-public-ip>/32"
terraform init && terraform plan && terraform apply
terraform output public_ips && terraform output private_ips
```

### Docker (on jenkins, tools and k8s-host)

```bash
sudo apt-get update && sudo apt-get install -y ca-certificates curl gnupg
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo $VERSION_CODENAME) stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
sudo apt-get update && sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
sudo usermod -aG docker ubuntu && newgrp docker
```

### Stage 2 needs SonarQube, and Stage 5 needs Nexus (on `tools`)

```bash
# Nexus: UI on 8081, Docker registry on 8082
docker volume create nexus-data
docker run -d --name nexus --restart unless-stopped -p 8081:8081 -p 8082:8082 -v nexus-data:/nexus-data sonatype/nexus3:3.71.0
docker exec nexus cat /nexus-data/admin.password        # first admin password

# SonarQube
sudo sysctl -w vm.max_map_count=262144
echo 'vm.max_map_count=262144' | sudo tee /etc/sysctl.d/99-sonarqube.conf
docker run -d --name sonar --restart unless-stopped -p 9000:9000 \
  -v sonar-data:/opt/sonarqube/data -v sonar-extensions:/opt/sonarqube/extensions -v sonar-logs:/opt/sonarqube/logs \
  sonarqube:lts-community
```

In the Nexus web page: **Administration > Repository > Repositories > Create repository > docker (hosted)**, name `docker-hosted`, HTTP port `8082`.

### Stages 1 to 5 need Jenkins and its tools (on `jenkins`)

```bash
# Jenkins
sudo apt-get install -y fontconfig openjdk-21-jre wget gnupg
sudo wget -O /etc/apt/keyrings/jenkins-keyring.asc https://pkg.jenkins.io/debian-stable/jenkins.io-2026.key
echo "deb [signed-by=/etc/apt/keyrings/jenkins-keyring.asc] https://pkg.jenkins.io/debian-stable binary/" | sudo tee /etc/apt/sources.list.d/jenkins.list > /dev/null
sudo apt-get update && sudo apt-get install -y jenkins
sudo systemctl enable --now jenkins
sudo cat /var/lib/jenkins/secrets/initialAdminPassword

# Let Jenkins use Docker, and install JDK 17 for Maven
sudo usermod -aG docker jenkins && sudo systemctl restart jenkins
sudo apt-get install -y openjdk-17-jdk

# Stage 4: Trivy
wget -qO - https://get.trivy.dev/deb/public.key | gpg --dearmor | sudo tee /usr/share/keyrings/trivy.gpg > /dev/null
echo "deb [signed-by=/usr/share/keyrings/trivy.gpg] https://get.trivy.dev/deb generic main" | sudo tee /etc/apt/sources.list.d/trivy.list
sudo apt-get update && sudo apt-get install -y trivy

# Stage 6: kubectl
curl -fsSL https://pkgs.k8s.io/core:/stable:/v1.36/deb/Release.key | sudo gpg --dearmor -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
echo "deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/v1.36/deb/ /" | sudo tee /etc/apt/sources.list.d/kubernetes.list
sudo apt-get update && sudo apt-get install -y kubectl

# Stage 5: let Docker push to the plain-HTTP Nexus registry
echo '{ "insecure-registries": ["<TOOLS_PRIVATE_IP>:8082"] }' | sudo tee /etc/docker/daemon.json
sudo systemctl restart docker
```

In the Jenkins web page: install the plugins Docker Pipeline, SonarQube Scanner and Kubernetes CLI. Then add a SonarQube server named `SonarQube` (URL `http://<TOOLS_PRIVATE_IP>:9000`, with a token), a credential `nexus-creds`, and a Pipeline job from SCM with Script Path `k8s/Jenkinsfile`. Put a `sonar-project.properties` file in the repo root.

### Stage 6 needs the Kubernetes cluster (on `k8s-host`)

```bash
# install kubectl as above, then kind
curl -Lo ./kind https://kind.sigs.k8s.io/dl/v0.33.0/kind-linux-amd64
chmod +x ./kind && sudo mv ./kind /usr/local/bin/kind

cat > ~/kind-config.yaml <<'EOF'
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
  - role: control-plane
    extraPortMappings:
      - containerPort: 30080
        hostPort: 30080
        protocol: TCP
EOF
kind create cluster --name kind-devsecops-cluster --config ~/kind-config.yaml

# let the cluster pull from the Nexus registry
docker exec kind-devsecops-cluster-control-plane mkdir -p /etc/containerd/certs.d/<TOOLS_PRIVATE_IP>:8082
docker exec kind-devsecops-cluster-control-plane bash -c 'cat <<EOF > /etc/containerd/certs.d/<TOOLS_PRIVATE_IP>:8082/hosts.toml
server = "http://<TOOLS_PRIVATE_IP>:8082"

[host."http://<TOOLS_PRIVATE_IP>:8082"]
  capabilities = ["pull", "resolve"]
  skip_verify = true
EOF'

# let Jenkins reach the cluster API
sudo apt-get install -y socat
KIND_PORT=$(grep -oE 'https://127\.0\.0\.1:[0-9]+' ~/.kube/config | head -n1 | cut -d: -f3)
nohup socat TCP-LISTEN:6443,bind=<K8S_HOST_PRIVATE_IP>,fork,reuseaddr TCP:127.0.0.1:${KIND_PORT} >/tmp/socat-k8s.log 2>&1 &
kind get kubeconfig --name kind-devsecops-cluster | base64 -w 0; echo
```

On `jenkins`, install that kubeconfig for the `jenkins` user:

```bash
sudo mkdir -p /var/lib/jenkins/.kube
echo "<PASTE_BASE64_HERE>" | base64 -d | sed -e 's|server: https://127\.0\.0\.1:[0-9]*|server: https://<K8S_HOST_PRIVATE_IP>:6443|' | sudo tee /var/lib/jenkins/.kube/config > /dev/null
sudo sed -i '/certificate-authority-data:/d' /var/lib/jenkins/.kube/config
# add under the cluster entry:  insecure-skip-tls-verify: true   (lab shortcut, see Security notes)
sudo chown -R jenkins:jenkins /var/lib/jenkins/.kube && sudo chmod 600 /var/lib/jenkins/.kube/config
sudo -u jenkins kubectl get nodes
```

### Run it

Click **Build Now** in Jenkins (or push to GitHub), then open `http://<K8S_HOST_PUBLIC_IP>:30080`.

### What each stage runs

These are the commands inside `k8s/Jenkinsfile`:

| Stage | Command |
|---|---|
| 1 Checkout | `checkout scm` |
| 2 SonarQube Analysis | `sonar-scanner` (inside `withSonarQubeEnv('SonarQube')`) |
| 3 Docker Build | `mvn -f boardgame-app/pom.xml clean package -DskipTests`, then `docker build -f boardgame-app/Dockerfile -t devsecops-app:$BUILD_NUMBER boardgame-app`, then `docker tag` for the Nexus address |
| 4 Trivy Image Scan | `trivy image --exit-code 1 --severity HIGH,CRITICAL devsecops-app:$BUILD_NUMBER` |
| 5 Nexus Push | `docker login` with `nexus-creds`, then `docker push <TOOLS_PRIVATE_IP>:8082/devsecops-app:$BUILD_NUMBER` (and `:latest`) |
| 6 Deploy to kind Cluster | `sed` the image name into `k8s/deployment.yaml`, then `kubectl apply -f` the deployment and `k8s/service.yaml`, then `kubectl rollout status deployment/devsecops-app --timeout=120s` |

## Pipeline stages

| # | Stage | Tool | Fails the build if |
|---|---|---|---|
| 1 | Checkout | Git | Repo or Jenkinsfile not found |
| 2 | SonarQube Analysis | SonarScanner | Scanner cannot reach SonarQube |
| 3 | Docker Build | Maven, Docker | Compile or image build fails |
| 4 | Trivy Image Scan | Trivy | Any HIGH or CRITICAL vulnerability |
| 5 | Nexus Push | Docker | Login or push fails |
| 6 | Deploy to kind Cluster | kubectl | Pods not ready in 2 minutes |

![Jenkins](docs/images/jenkins.png)
![Trivy](docs/images/trivy.png)
![SonarQube](docs/images/sonar_projects.png)
![Nexus](docs/images/nexus.png)
![Kubernetes](docs/images/kubectl.png)

## Check before you run any command

- **Right server?** Check the prompt or run `hostname`.
- **Did an IP change?** Run `terraform output public_ips` after every restart. Servers talk to each other on **private** IPs. Your browser uses **public** IPs.
- **Did your own IP change?** Update `my_ip_cidr` and apply again.
- **Can server A reach server B?** `nc -zv -w 5 <private-ip> <port>`
- **Enough memory?** `free -h`. kind needs about 4 GB.
- **Can Jenkins reach the cluster?** `sudo -u jenkins kubectl get nodes`
- **Valid YAML?** `kubectl apply --dry-run=client -f file.yaml`
- **About to commit a secret?** Check `git status` and `.gitignore` (`*.pem`, `*.tfstate`).

## Common problems

| Problem | Cause | Fix |
|---|---|---|
| `permission denied ... docker.sock` | User not in `docker` group yet | `sudo usermod -aG docker <user>` then `newgrp docker` |
| `docker login` to Nexus times out | Wrong IP or port 8082 not published | Use the private IP and run Nexus with `-p 8082:8082` |
| Docker refuses to push | Registry uses HTTP | Add it to `insecure-registries` and restart Docker |
| Pods in `ImagePullBackOff` | kind runtime does not trust the HTTP registry | Add `hosts.toml` inside the kind node, delete the pods |
| Jenkins cannot reach the cluster | kubeconfig points to `127.0.0.1` | Use `socat` and a private-IP kubeconfig |
| Everything slow, TLS timeouts | Server too small | Use at least 4 GB RAM for `k8s-host` |
| Trivy fails the build | Vulnerable dependencies or old base image | Upgrade dependencies and the base image |

## After a stop / start

Public IPs change, the `socat` forward stops, and the kind container may be stopped.

```bash
terraform output public_ips
docker start kind-devsecops-cluster-control-plane                  # on k8s-host
# restart the socat forward on k8s-host, then on jenkins:
sudo -u jenkins kubectl get nodes
```

## Security notes

Done:
- Trivy blocks HIGH and CRITICAL findings before deploy
- Passwords live in the Jenkins credential store
- Firewall allows web ports and SSH only from one IP
- The app runs as a non-root user

Known shortcuts in this lab:
- Kubernetes TLS check is skipped (`insecure-skip-tls-verify`). Better: add the server IP to `certSANs`
- Nexus registry runs over HTTP. Better: put HTTPS in front
- `socat` is started by hand. Better: make it a `systemd` service
- Private IPs are hard-coded in the Jenkinsfile. Better: Elastic IPs or DNS
- SonarQube 9.9.8 with the embedded database is for evaluation only

## Clean up

```bash
cd terraform && terraform destroy
```

## Next steps

- Elastic IPs and a proper certificate for the cluster API
- Unit tests and coverage (the build skips tests, so coverage shows 0%)
- Quality Gate inside the pipeline, smoke test and automatic rollback
- Monitoring with Prometheus and Grafana (in progress)

## Author

**Smruti Ranjan Parida** — Cloud / DevOps Engineer
