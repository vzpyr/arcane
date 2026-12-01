pub fn tune_allocator() {
    unsafe {
        libc::mallopt(libc::M_ARENA_MAX, 2);
    }
}

pub fn trim_allocator() {
    unsafe {
        libc::malloc_trim(0);
    }
}
