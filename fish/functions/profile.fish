# AWS profile switcher with SSO login by default
function profile --description "Switch AWS profile and log in via SSO"
    set -l do_logout 0
    set -l no_login 0
    set -l do_relogin 0

    for arg in $argv
        switch $arg
            case --logout -l
                set do_logout 1
            case --no-login -n
                set no_login 1
            case --relogin -r
                set do_relogin 1
            case --help -h
                echo "Usage: profile [options]"
                echo ""
                echo "Options:"
                echo "  -l, --logout     Log out of the current AWS SSO profile and unset env vars"
                echo "  -n, --no-login   Switch profile without triggering SSO login"
                echo "  -r, --relogin    Re-login to the current AWS SSO profile without switching"
                echo "  -h, --help       Show this help message"
                return 0
            case '*'
                echo "Unknown option: $arg"
                echo "Run 'profile --help' for usage."
                return 1
        end
    end

    set -l active_profile "$AWS_PROFILE"
    if test -z "$active_profile"
        set active_profile dev
    end

    if test "$do_relogin" = 1
        echo "Logging in to AWS SSO for profile: $active_profile"
        aws sso login --profile "$active_profile"
        return 0
    end

    if test "$do_logout" = 1
        echo "Logging out of AWS SSO for profile: $active_profile"
        aws sso logout --profile "$active_profile"
        set -e AWS_PROFILE
        set -e ENV_NAME
        echo "Unset AWS_PROFILE and ENV_NAME"
        return 0
    end

    # ensure AWS config exists
    set -l aws_config_file "$HOME/.aws/config"
    if not test -f "$aws_config_file"
        echo "AWS config file not found at $aws_config_file"
        return 1
    end

    # pick a profile via fzf
    set -l choice (
        aws configure list-profiles | sort | fzf \
            --height=~13 \
            --layout=reverse \
            --border=rounded \
            --info=hidden \
            --color="bg:-1,bg+:-1,gutter:-1" \
            --prompt="AWS profile> "
    )
    or return 0

    if test -z "$choice"
        set choice dev
    end
    set -gx AWS_PROFILE "$choice"

    # propagate any custom env_name
    set -l env_name (aws configure get env_name --profile "$choice")
    if test -z "$env_name"
        echo "Warning: no env_name configured for profile '$choice', ENV_NAME will be unset"
        set -e ENV_NAME
    else
        set -gx ENV_NAME "$env_name"
    end

    # skip login if requested
    if test "$no_login" = 1
        echo "Skipping SSO login for profile: $choice"
        return 0
    end

    # check whether credentials are still valid
    if aws sts get-caller-identity --profile "$choice" >/dev/null 2>&1
        echo "AWS credentials valid for profile: $choice"
    else
        echo "Logging in to AWS SSO for profile: $choice"
        aws sso login --profile "$choice"
    end
end
