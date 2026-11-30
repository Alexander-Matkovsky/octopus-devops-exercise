output "url" {
  description = "The app, served by the nginx load balancer on the VM"
  value       = "http://${aws_instance.app.public_ip}"
}

output "instance_id" {
  value = aws_instance.app.id
}

output "shell" {
  description = "Shell on the VM without SSH keys or an open port 22"
  value       = "aws ssm start-session --target ${aws_instance.app.id} --region ${var.region}"
}
