output "acm_certificate_arn" {
  description = "Certificate that consumers must use."
  value       = var.legacy_certificate == "serve" ? aws_acm_certificate.legacy[0].arn : aws_acm_certificate_validation.p384.certificate_arn
}

output "legacy_certificate_arn" {
  description = "Retained pre-#98 certificate, if any."
  value       = one(aws_acm_certificate.legacy[*].arn)
}
