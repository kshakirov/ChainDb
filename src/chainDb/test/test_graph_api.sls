(import (chezscheme)
	(chainDb commands)
	(chainDb arena))

(display "Populating graph")
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;; arena -init ;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;(define arena-size 4096)
(define arena-size ( * 32  1024 1024))
(define arena (create-arena arena-size))

(arena-init arena arena-size)

(call-with-input-file "wiki-Vote-short.txt"
  (lambda (port)
    (let loop ()
      (let [
	     (line (get-line port))
	    ]
        (unless (eof-object? line)
	  (let* [
		(s-port (open-string-input-port line))
		(node-1 (read s-port))
		(node-2 (read s-port))
		(node-1-str (string-append "node/" (number->string node-1)))
		(node-2-str (string-append "node/" (number->string node-2)))
		(wiki-edge (string-append "wiki-" node-1-str "-" node-2-str))
		]
	    (add-node (string->bytevector  node-1-str  (native-transcoder)) (string->bytevector (number->string node-1)  (native-transcoder)) arena)
	    (add-node (string->bytevector  node-2-str  (native-transcoder)) (string->bytevector (number->string node-2)  (native-transcoder)) arena)
	    (add-edge (string->bytevector node-1-str  (native-transcoder))   (string->bytevector wiki-edge  (native-transcoder)) (string->bytevector  node-2-str  (native-transcoder)) (string->bytevector "living  together"  (native-transcoder)) arena)

            (display node-2)
	  
	  (newline)
          (loop)))))))

(define ch-30 (prefix-scan arena #vu8(2 7 0 0 0 110 111 100 101 47 51 48)))
(display ch-30)
(define gen-dfs
  (make-dfs-generator
    (lambda (y)
      (dfs-traverse-cont ch-30 arena y))))

(when ch-30 
  (display (gen-dfs))
  (display (gen-dfs))
  (display (gen-dfs))
  (display (gen-dfs))
  (display (gen-dfs))
  (display (gen-dfs))
  (newline)
  )

(define (lambda-with-async-and-counter counter-init async-yield)
  (let [(counter counter-init) ]
    (lambda(v)
      (set! counter (+ counter 1))
      (display (string-append "counter = " (number->string counter) "\n"))
      (when (zero? (mod counter 2))
	(async-yield (number->string  counter))))))

(define (very-long-job yield)
  (let [(root (prefix-scan arena #vu8(2)))]
    (dfs-traverse-cont root arena yield)
    ))
(very-long-job (lambda-with-async-and-counter 0 (lambda(v) (display (string-append "XXX ASYNC YIELD =" v "  XXX\n")))))
      
