(import (chezscheme)
	(chainDb commands)
	(chainDb arena)
	(chainDb test graph-workload))


;;(load-shared-object #f)
(define SOCKET_PROTOCOL_DEFAULT 0)
(define AF_UNIX 1)
(define SOCK_STREAM 1)
;;( define c-memcpy
;;  (foreign-procedure "memcpy" (void* u8* size_t) void*))
(define c-socket
  (foreign-procedure "socket"( int int int) int))

;; this one we now should build in scheme 
;; struct sockaddr_un {
;;     unsigned char sun_len;
;;     sa_family_t   sun_family;
;;     char          sun_path[104];
;; };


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

(define socket-path "/tmp/my_sock.sock")
(define c-bind
  (foreign-procedure "bind" (int  sockaddr-un*  unsigned-32) int))

(define c-kqueue
  (foreign-procedure "kqueue" () int))

(define c-accept
  (foreign-procedure "accept" (int void* void*) int))

(define c-read 
  (foreign-procedure "read" (int u8* size_t) integer-64))
(define *ready-queue* '())
(define c-write
  (foreign-procedure "write" (int u8* size_t) integer-64))
(define c-close
  (foreign-procedure "close" (int) int)
  )
(define (fake-process-task n);; it will be a clojure anyway
  (lambda() 
    (display (string-append "fake full processed:   "  (number->string n) " times " ))
  'done)
  )
(define (accept-client s kq)
  (	let* [
	     (fd (c-accept s 0 0))
	     (client-ptr (create-kevent-ptr fd))
	     ]
    (c-kevent kq (ftype-pointer-address  client-ptr) 1 0 0 0)
    )
  )
	     


(define (temp-wrapper  fd fn response)
  (lambda()
     (fn)
     (c-write fd response (bytevector-length response))
     (c-close fd)
     )
  )

(define (read-client-fd fd)
  (let* [
	(buf (make-bytevector 64 0))
	(rb (c-read fd buf 64))
	(response (string->bytevector "pong" (native-transcoder)))
	(yield-lambda (lambda (x) (format #t"~n Result is ~a ~n" x)))

	]
	     (format #t "~%[READ] fd=~s rb=~s~%" fd rb)
    	     (assert (>= fd 0))
	     (display (bytevector->string buf (native-transcoder)))

	     (set! *ready-queue* (append *ready-queue* (list
							(temp-wrapper fd (run-cmd (copy-cmd-only buf  rb) yield-lambda) response)
							)
					 )
		   )

	     )
)
  (define (spawn task-thunk)
    (set! *ready-queue* (append *ready-queue* (list task-thunk))))

  ;; Аварийный выход из текущей задачи обратно в цикл диспетчера
  ;; Кооперативная уступка дороги (Квантование времени)
  (define (async-yield task-name)
    (call/cc
     (lambda (k-task)
       (display (string-append "   [YIELD] Задача <" task-name "> уступает дорогу. Сохраняем стек и уходим в хвост...\n"))
       ;; Упаковываем снимок стека в лямбду и кладем в конец очереди
       (spawn (lambda () (k-task #t)))
       ;; Выпрыгиваем в диспетчер
       (dispatcher-abort))))


(define *dispatcher-continuation* #f)
(define (dispatcher-abort)
  (*dispatcher-continuation* #t))
(define (copy-cmd-only buf rb)
  (let ((out (make-bytevector rb 0)))
    (bytevector-copy! buf 0 out 0 rb)
    out))

(define graph-arena-size (* 32 1024 1024))
(define graph-arena (create-arena graph-arena-size))
(arena-init graph-arena graph-arena-size)
(load-wiki-graph graph-arena "wiki-Vote-short.txt")
(spawn (make-out-scan-task graph-arena 2 async-yield))

(let*
    [
     (s  (c-socket AF_UNIX SOCK_STREAM SOCKET_PROTOCOL_DEFAULT))
     (sock-addr (string->bytevector "/tmp/my_sock.sock" (native-transcoder)))
     (sock-addr-len (bytevector-length sock-addr))

     ]
  (delete-file socket-path)
  (create-sockaddr-un sock-addr sock-addr-len)
  (unless (=  (c-bind s addr-ptr (ftype-sizeof sockaddr-un)) 0)
    (error 'bind "failed"))
  (let* [
	 (listen (c-listen s 64))
	 (kq (c-kqueue ))
	 (change-ptr (create-kevent-ptr s))
	 (event-ptr (create-kevent-ptr s))

	 ]

    	(unless ( =  
		  (c-kevent kq (ftype-pointer-address  change-ptr) 1 0 0 0) 0)
	  (error 'kevent "failed"))
   ;; (let* [

	  ;; (fd (c-accept s 0 0))
	  ;; (client-ptr (create-kevent-ptr fd))
	   ;;( read-on-accept  (c-kevent kq (ftype-pointer-address  client-ptr) 1 0 0 0) )
	  ;; (wait-for-accept (c-kevent kq 0 0 (ftype-pointer-address  client-ptr)  1 0))
	  ;; (buf (make-bytevector 4 0))
	;;   (rb (c-read fd buf 4))
	  ;;  ]
	   
      ;;(assert (>= fd 0))
      ;;(assert (= (ftype-ref  kevent  (ident) client-ptr) fd))
      ;;(display (bytevector-s8-ref buf 0))
     ;; (assert (>= read-on-accept 0))
     ;; (assert (> kq -1))
     ;; (assert (> listen -1))
     ;; (assert (> s -1))
	;; (assert (>= (ftype-ref kevent (ident) change-ptr ) 0))
      (let loop [ (n 0) ] ;; temporally limited
	(if (null? *ready-queue*)
	    (display "\nnothing to do\n")
	     (call/cc
              (lambda (k-dispatcher)
		(set! *dispatcher-continuation* k-dispatcher)
             
		;; Извлекаем первую задачу (FIFO)
		(let* (
		       (next-task (car *ready-queue*))
		       (ignored (set! *ready-queue* (cdr *ready-queue*)))
		       (response (next-task))
		       )
	
               
		  (display "\n[DISPATCHER] Начинаю такт выполнения следующей задачи...\n")
		  ;; Запускаем задачу
		  (when (bytevector? response)
		  (format #t"~n task returned ~s ~n" (bytevector->string response (native-transcoder))))
               
		  ;; Если задача дошла до конца и не сделала abort/yield — выкидываем её из ядра
		  (display "[DISPATCHER] Задача успешно завершилась и стерта из памяти.\n")
		  (dispatcher-abort)))))
	     
	     
	
	(unless  ( =      (c-kevent kq 0 0 (ftype-pointer-address  event-ptr)  1 0)  1) ;;changed to 0 
	  (error 'kevent-wake "failed")
	  )
	   (let* [
		  (fd ( ftype-ref kevent (ident) event-ptr))
;;	  (fd (c-accept s 0 0))
;;	  (client-ptr (create-kevent-ptr fd))
;;	  ( read-on-accept  (c-kevent kq (ftype-pointer-address  client-ptr) 1 0 0 0) )
	  ;;(wait-for-accept (c-kevent kq 0 0 (ftype-pointer-address  client-ptr)  1 0))
	  ;; (buf (make-bytevector 64 0))
	  ;; (rb (c-read fd buf 64))
	  ;; (response (string->bytevector "pong" (native-transcoder)))
	  ;; (yield-lambda (lambda (x) (format #t"~n Result is ~a ~n" x)))

	  ]
	     (if (= s  fd)
		 (accept-client fd kq)
		 (read-client-fd fd)
	       )
	     ;; (assert (>= fd 0))
	     ;; (display (bytevector->string buf (native-transcoder)))

	     ;; (set! *ready-queue* (append *ready-queue* (list (run-cmd (copy-cmd-only buf  rb) yield-lambda))))
	     
	     ;; (c-write fd response (bytevector-length response))
	     ;; (c-close fd)
	     )

	
	(if (= n 10 )
	    (display "done\n")
	    (loop (+ n 1))))
	
      ) 
    )


