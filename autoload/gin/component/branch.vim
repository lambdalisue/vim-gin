function! s:joined(separator) abort
  let l:names = [gin#component#get('branch'), gin#component#get('upstream')]
  return join(filter(l:names, '!empty(v:val)'), a:separator)
endfunction

function! gin#component#branch#ascii() abort
  return s:joined(' -> ')
endfunction

function! gin#component#branch#unicode() abort
  return s:joined(' → ')
endfunction
