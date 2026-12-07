# Copy the short hash of HEAD to the clipboard and print it
function shorthash --description "Copy short HEAD hash to clipboard"
    set -l hash (git rev-parse --short HEAD 2>/dev/null)
    or return 1
    printf '%s' "$hash" | pbcopy
    echo "$hash"
end
