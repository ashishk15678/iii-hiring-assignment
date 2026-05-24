output "api_gateway_public_ip" {
  description = "Auto-assigned public IP of the engine/nginx VM. Not an Elastic IP — it changes on stop/start."
  value       = aws_instance.engine.public_ip
}

output "engine_private_ip" {
  description = "Private IP of the engine VM (used by workers to connect)."
  value       = aws_instance.engine.private_ip
}

output "caller_worker_private_ip" {
  value = aws_instance.caller_worker.private_ip
}

output "inference_worker_private_ip" {
  value = aws_instance.inference_worker.private_ip
}

output "fck_nat_public_ip" {
  description = "Auto-assigned public IP of the fck-nat instance."
  value       = aws_instance.fck_nat.public_ip
}

output "curl_health" {
  description = "Health-check command."
  value       = "curl http://${aws_instance.engine.public_ip}/health"
}

output "curl_inference" {
  description = "Sample inference request."
  value       = <<-EOT
    curl -X POST http://${aws_instance.engine.public_ip}/v1/chat/completions \
      -H "Content-Type: application/json" \
      -d '{"messages":[{"role":"user","content":"What is 2 + 2?"}]}'
  EOT
}

output "ssh_engine" {
  description = "SSH into the engine VM (then jump to workers from there)."
  value       = "ssh -i ~/.ssh/<your-key>.pem ec2-user@${aws_instance.engine.public_ip}"
}

output "ssh_worker_via_bastion" {
  description = "SSH into a private worker via the engine as jump host."
  value       = "ssh -J ec2-user@${aws_instance.engine.public_ip} ec2-user@${aws_instance.caller_worker.private_ip}"
}
