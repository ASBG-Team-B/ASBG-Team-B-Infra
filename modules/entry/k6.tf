############################################
# k6 부하 생성기 EC2 (Public 서브넷, 고정 EIP, 접속은 SSM만)
############################################

data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_iam_role" "k6" {
  name = "${var.name}-k6-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
  tags = var.tags
}

# SSH 대신 Session Manager로 접속 → 인바운드 포트를 열 필요 없음
resource "aws_iam_role_policy_attachment" "k6_ssm" {
  role       = aws_iam_role.k6.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "k6" {
  name = "${var.name}-k6-profile"
  role = aws_iam_role.k6.name
}

resource "aws_instance" "k6" {
  ami                         = data.aws_ssm_parameter.al2023.value
  instance_type               = var.k6_instance_type
  subnet_id                   = var.public_subnet_ids[0]
  vpc_security_group_ids      = [aws_security_group.k6.id]
  iam_instance_profile        = aws_iam_instance_profile.k6.name
  associate_public_ip_address = false # 고정 EIP를 따로 붙임

  metadata_options {
    http_tokens = "required" # IMDSv2
  }

  root_block_device {
    volume_size = 20
    volume_type = "gp3"
    encrypted   = true
  }

  user_data = <<-EOF
    #!/bin/bash
    set -eux
    dnf install -y https://dl.k6.io/rpm/repo.rpm
    dnf install -y k6
    # 커넥션을 많이 여는 부하 테스트용 파일 디스크립터 상향
    echo "* soft nofile 250000" >> /etc/security/limits.conf
    echo "* hard nofile 250000" >> /etc/security/limits.conf
    mkdir -p /opt/k6
    cat > /opt/k6/env.sh <<'ENV'
    export TARGET_URL="http://${var.api_record_name}.${var.internal_domain}"
    ENV
  EOF

  # 다시 만들면 사설 IP가 바뀌어 WAF 예외도 바뀜 → user_data 변경으로 교체되지 않게
  lifecycle {
    ignore_changes = [ami, user_data, associate_public_ip_address]
  }

  tags = merge(var.tags, { Name = "${var.name}-k6" })
}

resource "aws_eip" "k6" {
  domain   = "vpc"
  instance = aws_instance.k6.id
  tags     = merge(var.tags, { Name = "${var.name}-k6-eip" })
}
