" Statusline components, such as
"
"   set statusline+=%{gin#component#get('branch')}
"
" A component never fails and never runs git while the statusline is drawn:
" it shows what the last refresh found. Refreshes run in the background and
" fire User GinComponentPost when a component changed.

function! gin#component#get(name) abort
  return luaeval('require("gin.host.entry").component(_A)', a:name)
endfunction

function! gin#component#touch(...) abort
  call luaeval('require("gin.host.entry").touch_components(_A)', get(a:000, 0, 0))
endfunction
