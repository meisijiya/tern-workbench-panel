launch_key=""
		if [ -n "$launch_key" ]; then
			"$tern_bin" kill session "$launch_session" --window "$launch_key" --json >/dev/null 2>&1 || true
		fi
	launch_key="$key"