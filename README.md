# Margin on Amazon EC2

Margin is a voice and whiteboard tutor. This repository covers the deployment of its Next.js server and SQLite database on Amazon Linux. The application bundle, user lessons and sign-in data are private.

```text
Local browser → Session Manager tunnel → loopback port 4317 → Next.js → SQLite on encrypted EBS
                                                              ↑
                                        SHA-256 verified release from private S3
```

## Infrastructure

- [CloudFormation template](stack.yml) creates a Graviton EC2 instance, an encrypted 12 GiB gp3 root disk and a private release bucket. The security group has no inbound rules. The instance has a public IP for outbound connectivity.
- The EC2 role uses Systems Manager and can read objects under the release prefix. The installer verifies the archive against the supplied checksum before extraction.
- [Installer](install.sh) builds the app under a dedicated Linux user, registers a systemd service and checks the health endpoint. The app binds to localhost.
- A systemd timer stops the instance four hours after boot. Storage can still incur charges while the server is stopped.

## Verification

The original deployment was tested for private browser access, saved lessons, speech synthesis and transcription. This public copy contains the infrastructure and installer only. You can check both files locally without deploying anything.

```bash
bash -n install.sh
cfn-lint stack.yml
```

The template takes a VPC ID, subnet ID and an ARM64 image parameter. Deploying the template creates billable resources. The separate installer requires a trusted release archive and its SHA-256 checksum. Deleting the instance also deletes its root disk. Back up any lesson data before teardown.
