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

    if test "$do_relogin" = 1
        if test -z "$AWS_PROFILE"
            echo "No active AWS profile to re-login to"
            return 1
        end
        echo "Logging in to AWS SSO for profile: $AWS_PROFILE"
        aws sso login --profile "$AWS_PROFILE"
        return 0
    end

    if test "$do_logout" = 1
        if test -z "$AWS_PROFILE"
            echo "No active AWS profile to log out from"
            return 1
        end
        echo "Logging out of AWS SSO for profile: $AWS_PROFILE"
        aws sso logout --profile "$AWS_PROFILE"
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
    set -l choice (aws configure list-profiles | sort | fzf --prompt "Choose active AWS profile:")
    or return 0

    if test -z "$choice"
        set choice default
    end
    set -gx AWS_PROFILE "$choice"

    # propagate any custom env_name
    set -l env_name (aws configure get env_name --profile "$AWS_PROFILE")
    if test -z "$env_name"
        echo "Warning: no env_name configured for profile '$AWS_PROFILE', ENV_NAME will be unset"
        set -e ENV_NAME
    else
        set -gx ENV_NAME "$env_name"
    end

    # skip login if requested
    if test "$no_login" = 1
        echo "Skipping SSO login for profile: $AWS_PROFILE"
        return 0
    end

    # check whether credentials are still valid
    if aws sts get-caller-identity --profile "$AWS_PROFILE" >/dev/null 2>&1
        echo "AWS credentials valid for profile: $AWS_PROFILE"
    else
        echo "Logging in to AWS SSO for profile: $AWS_PROFILE"
        aws sso login --profile "$AWS_PROFILE"
    end
end
