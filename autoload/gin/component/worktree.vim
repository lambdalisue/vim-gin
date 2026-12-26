function! gin#component#worktree#name() abort
  if get(g:, 'gin_lua')
    return gin#component#get('worktree')
  endif
  let component = 'component:worktree:name'
  call gin#internal#component#init(component)
  return gin#internal#component#get(component)
endfunction

function! gin#component#worktree#full() abort
  if get(g:, 'gin_lua')
    return gin#component#get('root')
  endif
  let component = 'component:worktree:full'
  call gin#internal#component#init(component)
  return gin#internal#component#get(component)
endfunction
