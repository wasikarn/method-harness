# Prints one report line: name, then value.
format_line() {
  printf "%-10s %5s\n" "$1" "$2"
}

# Prints the closing total line.
format_total() {
  printf "%-10s %5s\n" "total" "$1"
}
