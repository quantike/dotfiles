# Block the clear command; Ctrl-L still clears via the clear-screen widget
function clear --description "Redirect to Ctrl-L"
    echo "Use 'Ctrl+L' to clear the screen"
    return 1
end
