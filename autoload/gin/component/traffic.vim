function! gin#component#traffic#ascii() abort
  if get(g:, 'gin_lua')
    return tr(gin#component#get('traffic'), '↑↓', '^v')
  endif
  let component = 'component:traffic:ascii'
  call gin#internal#component#init(component)
  return gin#internal#component#get(component)
endfunction

function! gin#component#traffic#unicode() abort
  if get(g:, 'gin_lua')
    return gin#component#get('traffic')
  endif
  let component = 'component:traffic:unicode'
  call gin#internal#component#init(component)
  return gin#internal#component#get(component)
endfunction
