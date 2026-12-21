# The NAS runs the Proxmox cluster's third quorum vote outside anything DSM manages, so a DSM
# upgrade could silently stop it; without it, rebooting either Proxmox node fences the other.
resource "datadog_monitor" "qnetd_unreachable" {
  name  = "Proxmox quorum device (qnetd on the NAS) unreachable"
  type  = "service check"
  query = "\"tcp.can_connect\".over(\"instance:qnetd\").by(\"instance\").last(3).count_by_status()"

  message = <<-EOT
    qnetd on the NAS (192.168.42.42:5403) is not answering: the Proxmox cluster is down to two
    votes. Re-run `make ansible-qdevice`.
    ${local.notify}
  EOT

  monitor_thresholds {
    critical = 2
    ok       = 1
  }

  notify_no_data    = true
  no_data_timeframe = 15

  tags = ["service:homelab", "managed-by:terraform"]
}
