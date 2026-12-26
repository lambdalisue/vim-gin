if exists('b:did_ftplugin')
  finish
endif
let b:did_ftplugin = 1

setlocal nolist nospell nomodeline

" A graph cannot go on in a wrapped line.
setlocal nowrap
