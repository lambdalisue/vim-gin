function! gin#component#branch#ascii() abort
  if get(g:, 'gin_lua')
    return join(filter([gin#component#get('branch'), gin#component#get('upstream')], '!empty(v:val)'), ' -> ')
  endif
  let component = 'component:branch:ascii'
  call gin#internal#component#init(component)
  return gin#internal#component#get(component)
endfunction

function! gin#component#branch#unicode() abort
  if get(g:, 'gin_lua')
    return join(filter([gin#component#get('branch'), gin#component#get('upstream')], '!empty(v:val)'), ' → ')
  endif
  let component = 'component:branch:unicode'
  call gin#internal#component#init(component)
  return gin#internal#component#get(component)
endfunction
