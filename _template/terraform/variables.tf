variable "region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "lab" {
  description = "Lab name. Prefixes every resource name and sets the Lab tag"
  type        = string
}
