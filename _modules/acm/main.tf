terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

locals {
  keep_legacy = var.legacy_certificate != "unset"

  # A wildcard and its base domain share one validation record. The sorted
  # order matches the record addresses created by terraform-aws-modules/acm;
  # changing it would delete and recreate live records.
  validation_domains = distinct([
    for d in sort(distinct(concat([var.domain_name], var.subject_alternative_names))) : trimprefix(d, "*.")
  ])

  # ACM issues the same CNAMEs to every certificate for a domain in an account.
  # Reading them from the retained certificate keeps them known at plan time, so
  # the records are not replaced while the new certificate is issued.
  validation_options = {
    for o in(local.keep_legacy ? aws_acm_certificate.legacy[0] : aws_acm_certificate.p384).domain_validation_options :
    trimprefix(o.domain_name, "*.") => o...
  }
}

resource "aws_acm_certificate" "p384" {
  domain_name               = var.domain_name
  subject_alternative_names = var.subject_alternative_names
  validation_method         = "DNS"
  key_algorithm             = var.key_algorithm

  lifecycle {
    create_before_destroy = true
  }
}

# The pre-#98 RSA certificate, formerly managed by terraform-aws-modules/acm.
moved {
  from = aws_acm_certificate.this[0]
  to   = aws_acm_certificate.legacy[0]
}

resource "aws_acm_certificate" "legacy" {
  count = local.keep_legacy ? 1 : 0

  domain_name               = var.domain_name
  subject_alternative_names = var.subject_alternative_names
  validation_method         = "DNS"

  lifecycle {
    ignore_changes = all
  }
}

resource "aws_route53_record" "validation" {
  count = length(local.validation_domains)

  zone_id = lookup(var.zones, local.validation_domains[count.index], var.zone_id)
  name    = local.validation_options[local.validation_domains[count.index]][0].resource_record_name
  type    = local.validation_options[local.validation_domains[count.index]][0].resource_record_type
  ttl     = 60
  records = [local.validation_options[local.validation_domains[count.index]][0].resource_record_value]

  allow_overwrite = true
}

resource "aws_acm_certificate_validation" "p384" {
  certificate_arn         = aws_acm_certificate.p384.arn
  validation_record_fqdns = aws_route53_record.validation[*].fqdn
}
