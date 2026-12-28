variable "domain_name" {
  description = "Primary domain name of the certificate."
  type        = string
}

variable "subject_alternative_names" {
  description = "Additional names covered by the certificate."
  type        = list(string)
  default     = []
}

variable "zone_id" {
  description = "Route 53 zone for validation records."
  type        = string
}

variable "zones" {
  description = "Per-domain zone overrides for validation records."
  type        = map(string)
  default     = {}
}

variable "key_algorithm" {
  description = "Key algorithm of the certificate. Only ECDSA P-384 is allowed."
  type        = string
  default     = "EC_secp384r1"

  validation {
    condition     = var.key_algorithm == "EC_secp384r1"
    error_message = "Managed certificates must use EC_secp384r1 (ECDSA P-384)."
  }
}

variable "legacy_certificate" {
  description = "Migration from RSA (#98): \"retain\" keeps the old certificate, \"serve\" also outputs it (rollback), \"unset\" removes it."
  type        = string
  default     = "unset"

  validation {
    condition     = contains(["unset", "retain", "serve"], var.legacy_certificate)
    error_message = "legacy_certificate must be \"unset\", \"retain\" or \"serve\"."
  }
}
