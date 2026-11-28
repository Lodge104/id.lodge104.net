locals {
  # Project-level constants shared across every environment and region.
  # project_name also names the (pre-existing) remote state bucket.
  project_name = "net-lodge104-thundyid"

  # Public Route53 zone that hosts every environment's managed-login domain.
  parent_zone = "lodge104.net"

  # prod serves id.lodge104.net directly; other envs serve <env>.id.lodge104.net.
  app_domain = "id.lodge104.net"
}
