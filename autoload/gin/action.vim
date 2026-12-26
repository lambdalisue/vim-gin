" Completes the action names of the current vim-gin buffer, for the prompt of
" the choice action.
function! gin#action#complete(arglead, cmdline, cursorpos) abort
  return filter(copy(get(b:, 'gin_actions', [])), { _, v -> stridx(v, a:arglead) == 0 })
endfunction
