resource "datadog_monitor" "immich_backup_late" {
  name  = "Immich's AWS backup hasn't succeeded for 48 hours"
  type  = "query alert"
  query = "min(last_15m):max:kubernetes_state.cronjob.duration_since_last_successful{kube_namespace:prod-immich,kube_cronjob:immich-backup} > 172800"

  message = <<-EOT
    New photos are not reaching AWS. Check `kubectl -n prod-immich get jobs` and the logs of the last
    immich-backup pod.
    ${local.notify}
  EOT

  monitor_thresholds {
    critical = 172800
  }

  # A backup that has never succeeded has no such metric.
  notify_no_data    = true
  no_data_timeframe = 30

  tags = ["service:immich", "managed-by:terraform"]
}
