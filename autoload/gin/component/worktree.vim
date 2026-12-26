function! gin#component#worktree#name() abort
  return gin#component#get('worktree')
endfunction

function! gin#component#worktree#full() abort
  return gin#component#get('root')
endfunction
