import os

// Printing a sum type or an interface in a branch does not free the locals of the branch.
const autofree_print_sum_in_branch_source = "struct Row {
	name string
	id   int
}

type Val = Row | int | string

fn text(n int) string {
	return 'text \${n}'
}

// This reuses storage that was freed by mistake.
fn reuse() {
	other := ['x'.repeat(6), 'y'.repeat(6)]
	assert other.len == 2
}

fn in_if(n int) {
	if n >= 0 {
		values := [Val(Row{text(n), n})]
		println(values[0])
		reuse()
		assert '\${values[0]}'.contains('text \${n}')
	}
}

fn in_match(n int) {
	match n {
		0, 1, 2 {
			name := text(n)
			value := Val(name.clone())
			println(value)
			reuse()
			assert name == 'text \${n}'
			assert value.type_name() == 'string'
		}
		else {}
	}
}

fn in_loop(n int) {
	for i in 0 .. 2 {
		values := {
			text(i): Val(text(n))
		}
		println(values)
		reuse()
		assert values[text(i)]! == Val(text(n))
	}
}

fn pair(n int) (string, int) {
	return text(n), n
}

fn in_multi_return(n int) {
	if n >= 0 {
		names := [text(n)]
		first, second := if n == 1 {
			inner := text(n)
			println(Val(text(n)))
			inner + '!', 2
		} else {
			pair(n)
		}
		reuse()
		assert names == ['text \${n}']
		assert first.starts_with('text \${n}')
		assert second in [n, 2]
	}
}

fn before_branch(n int) {
	println(Val(text(n)))
	if n >= 0 {
		names := [text(n)]
		println(names)
		reuse()
		assert names == ['text \${n}']
	}
}

fn main() {
	for n in 0 .. 3 {
		in_if(n)
		in_match(n)
		in_loop(n)
		in_multi_return(n)
		before_branch(n)
	}
	println('ok')
}
"

fn test_autofree_print_sum_in_branch() {
	root := os.join_path(os.vtmp_dir(), 'autofree_print_sum_in_branch_${os.getpid()}')
	os.mkdir_all(root) or { panic(err) }
	defer { os.rmdir_all(root) or {} }
	source := os.join_path(root, 'main.v')
	os.write_file(source, autofree_print_sum_in_branch_source) or { panic(err) }
	for mode in ['-autofree', '-ownership'] {
		for jobs in ['1', '4'] {
			os.setenv('VJOBS', jobs, true)
			out := os.exec([@VEXE, '-no-retry-compilation', '-no-memory-limit', '-nocache', mode,
				'-gc', 'none', 'run', source])
			assert out.exit_code == 0, '${mode} ${jobs}: ${out.output}'
			assert out.output.trim_space().ends_with('ok'), out.output
		}
	}
}
