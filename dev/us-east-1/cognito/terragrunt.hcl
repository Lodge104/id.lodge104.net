include "root" {
  path = find_in_parent_folders("root.hcl")
}

include "cognito" {
  path   = "${get_repo_root()}/_common/cognito-unit.hcl"
  expose = true
}
