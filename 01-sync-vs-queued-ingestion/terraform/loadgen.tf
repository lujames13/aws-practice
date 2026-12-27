# Load generator: no inbound access, controlled through Systems Manager.
data "aws_availability_zones" "available" {
  state = "available"
  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

data "aws_ec2_instance_type_offerings" "loadgen" {
  location_type = "availability-zone"
  filter {
    name   = "instance-type"
    values = ["t3.small"]
  }
}

data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_vpc" "loadgen" {
  cidr_block = "10.0.0.0/24"
  tags       = { Name = "${var.lab}-loadgen" }
}

resource "aws_internet_gateway" "loadgen" {
  vpc_id = aws_vpc.loadgen.id
}

resource "aws_subnet" "loadgen" {
  vpc_id     = aws_vpc.loadgen.id
  cidr_block = "10.0.0.0/28"
  availability_zone = sort(setintersection(
    data.aws_availability_zones.available.names,
    data.aws_ec2_instance_type_offerings.loadgen.locations,
  ))[0]
  map_public_ip_on_launch = true
}

resource "aws_route_table" "loadgen" {
  vpc_id = aws_vpc.loadgen.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.loadgen.id
  }
}

resource "aws_route_table_association" "loadgen" {
  subnet_id      = aws_subnet.loadgen.id
  route_table_id = aws_route_table.loadgen.id
}

resource "aws_security_group" "loadgen" {
  name        = "${var.lab}-loadgen"
  description = "Load generator: outbound HTTPS only"
  vpc_id      = aws_vpc.loadgen.id

  egress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_s3_bucket" "results" {
  bucket_prefix = "${var.lab}-results-"
  force_destroy = true
}

resource "aws_s3_object" "scripts" {
  for_each = toset(["load.js", "remote.sh"])
  bucket   = aws_s3_bucket.results.id
  key      = "scripts/${each.key}"
  source   = "${path.module}/../experiment/${each.key}"
  etag     = filemd5("${path.module}/../experiment/${each.key}")
}

data "aws_iam_policy_document" "loadgen_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "loadgen" {
  name               = "${var.lab}-loadgen"
  assume_role_policy = data.aws_iam_policy_document.loadgen_trust.json
}

resource "aws_iam_role_policy_attachment" "loadgen_ssm" {
  role       = aws_iam_role.loadgen.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

data "aws_iam_policy_document" "loadgen" {
  statement {
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = ["${aws_s3_bucket.results.arn}/*"]
  }
  statement {
    actions   = ["sqs:GetQueueAttributes"]
    resources = [aws_sqs_queue.ingest.arn]
  }
}

resource "aws_iam_role_policy" "loadgen" {
  name   = "results-and-queue-depth"
  role   = aws_iam_role.loadgen.id
  policy = data.aws_iam_policy_document.loadgen.json
}

resource "aws_iam_instance_profile" "loadgen" {
  name = "${var.lab}-loadgen"
  role = aws_iam_role.loadgen.name
}

resource "aws_instance" "loadgen" {
  ami                    = data.aws_ssm_parameter.al2023.insecure_value
  instance_type          = "t3.small"
  subnet_id              = aws_subnet.loadgen.id
  vpc_security_group_ids = [aws_security_group.loadgen.id]
  iam_instance_profile   = aws_iam_instance_profile.loadgen.name

  user_data = <<-EOT
    #!/bin/bash
    set -euo pipefail
    cd /tmp
    file=k6-v${var.k6_version}-linux-amd64.tar.gz
    base=https://github.com/grafana/k6/releases/download/v${var.k6_version}
    curl -fsSLO --retry 5 "$base/$file"
    curl -fsSL --retry 5 "$base/k6-v${var.k6_version}-checksums.txt" | grep " $file\$" | sha256sum -c -
    tar -xzf "$file" --strip-components=1 -C /usr/local/bin
  EOT

  metadata_options {
    http_tokens = "required"
  }
  root_block_device {
    volume_type = "gp3"
    encrypted   = true
  }
  volume_tags = {
    Project = "aws-practice"
    Lab     = var.lab
  }
  depends_on = [aws_route_table_association.loadgen, aws_iam_role_policy.loadgen]
}
