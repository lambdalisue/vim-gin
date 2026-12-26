if exists('b:did_ftplugin')
  finish
endif
let b:did_ftplugin = 1

setlocal nolist nospell nomodeline
setlocal nowrap nofoldenable nobuflisted

" Without it, ftplugin.vim leaves out a buffer read again after it was unloaded.
let b:undo_ftplugin = 'setlocal list< spell< modeline< wrap< foldenable< buflisted<'
