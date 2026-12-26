function! gin#component#traffic#ascii() abort
  return tr(gin#component#get('traffic'), '↑↓', '^v')
endfunction

function! gin#component#traffic#unicode() abort
  return gin#component#get('traffic')
endfunction
