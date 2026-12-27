variable "region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "lab" {
  description = "Lab name. Prefixes every resource name and sets the Lab tag"
  type        = string
}

variable "write_capacity" {
  description = "Write units per second for each table. This is the deliberate bottleneck"
  type        = number
  default     = 25
}

variable "consumer_concurrency" {
  description = "Maximum concurrent queue consumers (SQS event sources allow 2 or more)"
  type        = number
  default     = 2
}

variable "consumer_writes_per_second" {
  description = "Write pace per consumer. Concurrency x pace must stay below write_capacity"
  type        = number
  default     = 12
}

variable "k6_version" {
  description = "k6 release installed on the load generator"
  type        = string
  default     = "2.4.0"
}
