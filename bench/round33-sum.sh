# tree checksum: names, modes, contents
cd $1 && { find . -type f -print0 | sort -z | xargs -0 sha1sum; find . -printf '%p %m %y %l\n' | sort; } | sha1sum | cut -c1-12
