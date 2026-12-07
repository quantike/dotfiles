# Show the HTTP cat for a status code in kitty
function httpcat --description "Show the cat for an HTTP status code"
    kitten icat "https://http.cat/$argv[1].jpg"
end
