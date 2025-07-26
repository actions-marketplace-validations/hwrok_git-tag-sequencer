cmd="bash $GITHUB_ACTION_PATH/lib/get_next_sequence.sh --namespace=$HWS_NAMESPACE"

[[ -n "$HWS_KEY" ]] && cmd+=" --key=$HWS_KEY"
[[ -n "$HWS_ROOT_TAG" ]] && cmd+=" --root-tag=$HWS_ROOT_TAG"
[[ -n "$HWS_SEED" ]] && cmd+=" --seed=$HWS_SEED"
[[ "$HWS_WITH_CLEANUP" == "true" ]] && cmd+=" --with-cleanup"
[[ "$HWS_DRY_RUN" == "true" ]] && cmd+=" --dry-run"

output=$($cmd)

printf "\033[0;32msetting github outputs:\033[0m\n"
while IFS= read -r line; do
  key=${line%%=*}
  value=${line#*=}
  printf "\033[0;32m  %-10s [%s]\033[0m\n" "$key" "$value"
done <<< "$output"

echo
echo "$output" >> "$GITHUB_OUTPUT"
echo
