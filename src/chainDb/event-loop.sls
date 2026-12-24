(load-shared-object #f)
(library (chainDb event-loop)
  (export test-event-loop c-socket c-listen c-kevent create-kevent-ptr sockaddr-un*  create-sockaddr-un sockaddr-un addr-ptr kevent SOCKET_PROTOCOL_DEFAULT AF_UNIX SOCK_STREAM c-bind c-kqueue c-accept c-write c-close c-read timespec timeout)
  (import (chezscheme))
  (define (test-event-loop)
    (display "test")) 
  (define SOCKET_PROTOCOL_DEFAULT 0)
  (define AF_UNIX 1)
  (define SOCK_STREAM 1)
    (define c-memcpy
    (foreign-procedure "memcpy" (void* u8* size_t) void*))
  (define c-socket
    (foreign-procedure "socket"( int int int) int))


  (define c-listen
    (foreign-procedure "listen" ( int int) int))
  (define-ftype sockaddr-un
    (struct
      (sun_len    unsigned-8)
      (sun_family unsigned-8)
      (sun_path   (array 104 unsigned-8))))

  ;; this one below is just a draft

  (define c-kevent
    (foreign-procedure "kevent" (int void* int void* int void*) int))

  (define-ftype kevent
    (struct
      (ident  unsigned-64)
      (filter integer-16)
      (flags unsigned-16)
      ( fflags unsigned-32)
      (data unsigned-64)
      (udata void*)
      ))
  ;; this one shoud be added because we need a pointer


  ;; (define kevent-ptr
  ;;   (make-ftype-pointer kevent
  ;; 		      (foreign-alloc (ftype-sizeof kevent)))
  ;;   )

  (define (create-kevent-ptr  fd)
    (let [(kevent-ptr (make-ftype-pointer kevent
					  (foreign-alloc (ftype-sizeof kevent))) )]
      (ftype-set! kevent (ident) kevent-ptr fd)
      (ftype-set! kevent (filter) kevent-ptr -1)          ; EVFILT_READ
      (ftype-set! kevent (flags)  kevent-ptr 1)           ; EV_ADD
      (ftype-set! kevent (fflags) kevent-ptr 0)
      (ftype-set! kevent (data)   kevent-ptr 0)
      (ftype-set! kevent (udata)  kevent-ptr 0)
      
      kevent-ptr))


  (define-ftype sockaddr-un*
    (* sockaddr-un))

  (define addr-ptr
    (make-ftype-pointer sockaddr-un
			(foreign-alloc (ftype-sizeof sockaddr-un))))

  (define (create-sockaddr-un path path-len)
    ( ftype-set! sockaddr-un (sun_len) addr-ptr (ftype-sizeof sockaddr-un))
    (ftype-set! sockaddr-un (sun_family) addr-ptr AF_UNIX)
    (c-memcpy (+ (ftype-pointer-address  addr-ptr) 2) path path-len)
    
    )
  (define c-bind
  (foreign-procedure "bind" (int  sockaddr-un*  unsigned-32) int))

(define c-kqueue
  (foreign-procedure "kqueue" () int))

(define c-accept
  (foreign-procedure "accept" (int void* void*) int))

(define c-read 
  (foreign-procedure "read" (int u8* size_t) integer-64))

(define c-write
  (foreign-procedure "write" (int u8* size_t) integer-64))
(define c-close
  (foreign-procedure "close" (int) int)
  )
(define-ftype timespec
  (struct
    (tv_sec long)
    (tv_nsec long)))

(define timeout
  (make-ftype-pointer timespec
    (foreign-alloc (ftype-sizeof timespec))))


  )


