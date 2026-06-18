package mem_tracker

import "core:fmt"
import "core:mem"

@(private)
tracker: mem.Tracking_Allocator

init :: proc(allocator := context.allocator) -> mem.Allocator {
	mem.tracking_allocator_init(&tracker, context.allocator)
	return mem.tracking_allocator(&tracker)
}

destroy :: proc() {
	if len(tracker.allocation_map) <= 0 && len(tracker.bad_free_array) <= 0 {
		fmt.println("[LEAKS] :: No leaks or bad frees.. good job!!")
	} else {
		fmt.eprintln("[LEAKS] :: Leaks found...")
	}

	for _, leak in tracker.allocation_map {
		fmt.printf("%v leaked %m\n", leak.location, leak.size)
	}

	for bad_free in tracker.bad_free_array {
		fmt.printf("%v allocation %p was freed badly\n", bad_free.location, bad_free.memory)
	}

	mem.tracking_allocator_destroy(&tracker)
}

