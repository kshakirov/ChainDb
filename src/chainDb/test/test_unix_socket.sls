(import (chezscheme)
	(chainDb commands)
	(chainDb arena)
	(chainDb event-loop)
	(chainDb test graph-workload))




(define socket-path "/tmp/my_sock.sock")
(define *ready-queue* '())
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
    (display "in temp-wrapper")
    (display fn)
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
    (if (> rb 0 )
	(begin
	  (assert (>= fd 0))
	  (display (bytevector->string buf (native-transcoder)))
	  (set! *ready-queue* (append *ready-queue* (list
						     (temp-wrapper fd (run-cmd (copy-cmd-only buf  rb) yield-lambda) response)
						     )
				      )
		)

	  )
	(begin
	  (display "rb = 0 we don't create the task")
	  )
	))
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
  (display "copy\n")
  (let ((out (make-bytevector rb 0)))
    (bytevector-copy! buf 0 out 0 rb)
    out))

(define graph-arena-size (* 32 1024 1024))
(define graph-arena (create-arena graph-arena-size))
(arena-init graph-arena graph-arena-size)
;;(load-wiki-graph graph-arena "wiki-Vote-short.txt")
(define loaded
  (load-wiki-graph graph-arena "wiki-Vote.txt"))

(format #t "Loaded edges: ~a~n" loaded)
(spawn (make-out-scan-task graph-arena 2 async-yield))
(ftype-set! timespec (tv_sec) timeout 0)
(ftype-set! timespec (tv_nsec) timeout 0)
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

    (let loop [ (n 0) ] ;; temporally limited
      (if (null? *ready-queue*)
	  ;;(display "\nnothing to do\n")
	  #f
	  (call/cc
           (lambda (k-dispatcher)
	     (set! *dispatcher-continuation* k-dispatcher)
             
	     ;; Извлекаем первую задачу (FIFO)
	     (let* (
		    (next-task (car *ready-queue*))
		    (ignored (set! *ready-queue* (cdr *ready-queue*)))
		    (started (display "\n[DISPATCHER] Начинаю такт выполнения следующей задачи...\n"))
		    (response (next-task))
		    ;;(response (string->bytevector "pong" (native-transcoder)))
		    )
	       
	       ;; Запускаем задачу
	       (when (bytevector? response)
		 (format #t"~n task returned ~s ~n" (bytevector->string response (native-transcoder))))
               
	       ;; Если задача дошла до конца и не сделала abort/yield — выкидываем её из ядра
	       (display "[DISPATCHER] Задача успешно завершилась и стерта из памяти.\n")
	       (dispatcher-abort)))))
      

      (let ((rc (c-kevent kq 0 0
			  (ftype-pointer-address event-ptr)
			  1
			  (ftype-pointer-address timeout))))
	(cond
	 ((< rc 0)
	  (error 'kevent-wake "failed"))
	 ((> rc 0)
	  
	  (let ((fd (ftype-ref kevent (ident) event-ptr)))
	    (if (= s fd)
		(accept-client fd kq)
		(read-client-fd fd))))))
      
      ;; (unless  ( =      (c-kevent kq 0 0 (ftype-pointer-address  event-ptr)  1 0)  1) ;;changed to 0 
      ;; 	(error 'kevent-wake "failed")
      ;; 	)
      ;; (let* [
      ;; 	     (fd ( ftype-ref kevent (ident) event-ptr))

      ;; 	     ]
      ;; 	(if (= s  fd)
      ;; 	    (accept-client fd kq)
      ;; 	    (read-client-fd fd)
      ;; 	    )
      
      ;; 	)

      
      (if (= n 1000000 )
	  (display "done\n")
	  (loop (+ n 1))))
    
    ) 
  )


