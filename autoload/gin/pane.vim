" The panes of :GinPatch and its like: w:gin_pane tells what a pane is, and
" which buffer it was made for, as the window may show another one since.

" Put the hunk of the line into the pane in the middle, or do what dp does
" by itself where the window is no pane any more: a file keeps the mapping
" when its tab page was closed by hand.
function! gin#pane#put() abort
  let l:pane = get(w:, 'gin_pane', {})
  if empty(l:pane) || l:pane.bufnr != bufnr() || !bufloaded(l:pane.middle)
    execute 'normal!' (v:count ? v:count : '') . 'dp'
    return
  endif
  call luaeval('require("gin.host.entry").diffput(_A[1], _A[2], _A[3])',
        \ [l:pane.middle, l:pane.side, line('.')])
endfunction
