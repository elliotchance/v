import os

// With -autofree, a parameter or a local that holds a function can have the name of a function.
// A call of it is not a call of that function. Here `fresh` returns a new string, and `borrowed`,
// which each local `fresh` holds, returns a string that the user keeps. The caller must free the
// first and not the second.
const autofree_callee_hidden_by_local_source = "module main

type Maker = fn (&User) string

struct User {
	n string
}

struct Holder {
	cb fn (&User) string = unsafe { nil }
}

fn fresh(u &User) string {
	return 'fresh \${u.n.len}'
}

fn borrowed(u &User) string {
	return unsafe { u.n }
}

fn from_param(fresh fn (&User) string, u &User) string {
	return fresh(u)
}

fn from_alias(fresh Maker, u &User) string {
	return fresh(u)
}

fn from_if(fresh fn (&User) string, u &User, k int) string {
	return if k == 0 { fresh(u) } else { '' }
}

fn from_loop(u &User) string {
	fns := [borrowed]
	for fresh in fns {
		return fresh(u)
	}
	return ''
}

fn from_loop_match(u &User, k int) string {
	fns := [borrowed]
	for _, fresh in fns {
		return match k {
			0 { fresh(u) }
			else { '' }
		}
	}
	return ''
}

fn from_field(h Holder, u &User) string {
	fresh := h.cb
	return fresh(u)
}

fn from_guard(h ?Maker, u &User) string {
	if fresh := h {
		return fresh(u)
	}
	return ''
}

fn read_local(fresh fn (&User) string, u &User) int {
	s := fresh(u)
	return s.len
}

fn from_function(u &User) string {
	return fresh(u)
}

fn from_string_local(u &User) string {
	fresh := fresh(u)
	return fresh
}

fn main() {
	u := &User{
		n: 'user-xxxxxxxxxxxxxxx \${arguments().len}'
	}
	eprintln('KEPT 0x\${voidptr(u.n.str)}')
	mut total := 0
	eprintln('BEGIN kept')
	for _ in 0 .. 2 {
		a := from_param(borrowed, u)
		b := from_alias(borrowed, u)
		c := from_if(borrowed, u, 0)
		d := from_loop(u)
		e := from_loop_match(u, 0)
		f := from_field(Holder{borrowed}, u)
		g := from_guard(Maker(borrowed), u)
		total += a.len + b.len + c.len + d.len + e.len + f.len + g.len
		total += read_local(borrowed, u)
	}
	eprintln('END kept')
	mut new_total := 0
	eprintln('BEGIN new')
	for _ in 0 .. 2 {
		a := from_function(u)
		b := from_string_local(u)
		new_total += a.len + b.len
	}
	eprintln('END new')
	assert total == 16 * u.n.len
	assert new_total == 4 * 'fresh 22'.len
	assert u.n.starts_with('user-xxxxxxxxxxxxxxx ')
	println('ok')
}
"

fn region(output string, name string) string {
	assert output.contains('BEGIN ${name}\n'), output
	assert output.contains('END ${name}\n'), output
	return output.all_after('BEGIN ${name}\n').all_before('END ${name}\n')
}

fn test_autofree_callee_hidden_by_local() {
	root := os.join_path(os.vtmp_dir(), 'autofree_callee_hidden_by_local_${os.getpid()}')
	os.mkdir_all(root) or { panic(err) }
	defer { os.rmdir_all(root) or {} }
	source := os.join_path(root, 'main.v')
	os.write_file(source, autofree_callee_hidden_by_local_source) or { panic(err) }
	for jobs in ['1', '4'] {
		os.setenv('VJOBS', jobs, true)
		out := os.exec([@VEXE, '-no-retry-compilation', '-no-memory-limit', '-nocache', '-autofree',
			'-gc', 'none', '-d', 'trace_free', '-d', 'trace_malloc', 'run', source])
		assert out.exit_code == 0, '${jobs}: ${out.output}'
		assert out.output.contains('ok'), out.output
		ptr := out.output.all_after('KEPT ').all_before('\n')
		assert !region(out.output, 'kept').contains('free ptr: ${ptr}'), '${jobs}: ${out.output}'
		new := region(out.output, 'new')
		allocs := new.count('_v_malloc') + new.count('malloc_noscan')
		assert allocs > 0, out.output
		assert new.count('free ptr:') == allocs, '${jobs}: ${out.output}'
	}
}
