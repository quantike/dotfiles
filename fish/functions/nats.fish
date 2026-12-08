function nats --wraps nats --description "Use the NATS context for the active AWS environment"
    set -l active_profile "$AWS_PROFILE"
    if test -z "$active_profile"
        set active_profile dev
    end

    set -l env_name (aws configure get env_name --profile "$active_profile" 2>/dev/null)

    if not contains -- "$env_name" dev stage prod
        printf 'nats: profile "%s" has env_name "%s"; expected dev, stage, or prod\n' \
            "$active_profile" "$env_name" >&2
        return 2
    end

    command nats --context "$env_name" $argv
end
