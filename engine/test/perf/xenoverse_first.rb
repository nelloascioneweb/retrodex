# QA only: pick the first language without waiting for a key
RetrodexSource.patch_file('145_PSystem_System.rb', 'QA: language', [["  return Kernel.pbShowCommands(nil,commands)\n", "  return 0\n"]])
at_exit { System.puts("[QA] at_exit err=#{$!.inspect[0,200]} #{($!.backtrace||[]).first(12).join(" < ") rescue nil} scene=#{$scene.inspect[0,80]}") rescue nil }
