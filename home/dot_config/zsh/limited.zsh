export ENABLE_CLAUDEAI_MCP_SERVERS=false

if [[ -n $SUDO_HOME && $SUDO_HOME != $HOME ]]; then path=(${path:#$SUDO_HOME/*}); fi
if [[ -n $SSH_AUTH_SOCK && ! -w $SSH_AUTH_SOCK ]]; then unset SSH_AUTH_SOCK; fi

for _socket in /var/db/the-broker/run/exec.sock /run/norm-broker/exec.sock; do
  if [[ -S $_socket ]]; then
    export BROKER_SOCKET=$_socket
    break
  fi
done
unset _socket
