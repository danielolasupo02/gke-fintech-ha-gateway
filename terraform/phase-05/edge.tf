# Phase 05: the public edge. Static IP, TLS policy, and the Cloud Armor policy that the
# gateway's BackendConfig attaches to the load balancer.

resource "google_compute_global_address" "gateway" {
  name        = "fintech-gateway-ip"
  project     = var.project_id
  description = "Public address of the transaction gateway"
}

resource "google_compute_ssl_policy" "gateway" {
  name            = "fintech-gateway-tls"
  project         = var.project_id
  profile         = "MODERN"
  min_tls_version = "TLS_1_2"
}

resource "google_compute_security_policy" "gateway" {
  name        = "fintech-gateway-armor"
  project     = var.project_id
  description = "Allowlisted path, WAF rules and per-client rate limit"

  # Without this, attacks inside a JSON body are matched as plain text.
  advanced_options_config {
    json_parsing = "STANDARD"
    log_level    = "NORMAL"
  }

  # Rules run in priority order and the first match decides.
  rule {
    priority    = 1000
    action      = "deny(404)"
    description = "Hide everything outside /v1/, including the health endpoints"
    match {
      expr {
        expression = "!request.path.startsWith('/v1/')"
      }
    }
  }

  rule {
    priority    = 1100
    action      = "deny(403)"
    description = "SQL injection, OWASP CRS 4.22"
    match {
      expr {
        expression = "evaluatePreconfiguredWaf('sqli-v422-stable', {'sensitivity': 1})"
      }
    }
  }

  rule {
    priority    = 1200
    action      = "deny(403)"
    description = "Cross-site scripting, OWASP CRS 4.22"
    match {
      expr {
        expression = "evaluatePreconfiguredWaf('xss-v422-stable', {'sensitivity': 1})"
      }
    }
  }

  rule {
    priority    = 2000
    action      = "throttle"
    description = "Rate limit per client IP"
    match {
      versioned_expr = "SRC_IPS_V1"
      config {
        src_ip_ranges = ["*"]
      }
    }
    rate_limit_options {
      conform_action = "allow"
      exceed_action  = "deny(429)"
      enforce_on_key = "IP"
      rate_limit_threshold {
        count        = var.rate_limit_per_minute
        interval_sec = 60
      }
    }
  }

  # Every policy needs a default rule. Rule 2000 matches first, so this is never reached.
  rule {
    priority    = 2147483647
    action      = "deny(403)"
    description = "Default deny"
    match {
      versioned_expr = "SRC_IPS_V1"
      config {
        src_ip_ranges = ["*"]
      }
    }
  }
}
