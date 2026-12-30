# The stack pointer comes from the core's own reset value
        .section .start, "ax"
        call    main
1:      j       1b
