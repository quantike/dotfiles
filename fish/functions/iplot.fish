# Plot data inline in kitty via gnuplot
function iplot --description "Plot an expression inline with kitty icat"
    printf '%s\n' \
        "set terminal pngcairo enhanced font 'Fira Sans,10'" \
        "set autoscale" \
        "set samples 1000" \
        "set output '|kitten icat --stdin yes'" \
        'set object 1 rectangle from screen 0,0 to screen 1,1 fillcolor rgb"#fdf6e3" behind' \
        "plot $argv" \
        "set output '/dev/null'" | gnuplot
end
