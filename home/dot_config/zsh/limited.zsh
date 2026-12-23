export ENABLE_CLAUDEAI_MCP_SERVERS=false

for _socket in /var/db/the-broker/run/exec.sock /run/norm-broker/exec.sock; do
  if [[ -S $_socket ]]; then
    export BROKER_SOCKET=$_socket
    break
  fi
done
unset _socket
