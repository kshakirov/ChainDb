(import (chezscheme)
	(chainDb arena))

(define p (c-mmap 0 4096
                  (+ PROT_READ PROT_WRITE)
                  (+ MAP_PRIVATE MAP_ANON)
                  -1 0))

(define (dfs-traverse child  arena-base)
  (let [
	(next-first-child-idx (ftype-ref arena-node (first_child_idx) child))
	(next-first-sibling-idx (ftype-ref arena-node (next_sibling_idx) child))
	(value (get-value-or-else-false arena-base child))
	]
    (if value (display value)(display "no value: here will be no continuation"))
    (if (= next-first-child-idx 0)
	( display "first child is 0, this  branch is dead")
	(let* [
	       (first-child (arena-at arena-base next-first-child-idx))
	       ]
	  (dfs-traverse first-child arena-base)
	  )
	)
    (if (= next-first-sibling-idx 0)
	( display "first sibling  is 0, this  branch is dead")
	(let* [
	       (first-sibling (arena-at arena-base next-first-sibling-idx))
	       ]
	  (dfs-traverse first-sibling arena-base)
	  )
	)

    
    )
  )


;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;; ASSERTS;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
p;; p — указатель, или (void*)-1 = ошибк это указатель на начало памяти выделенной ммаз
;; арена ноде ввверху это структура или как интерпретировать 32 байта этой памяти, они конечно должы их начало кратно 32 
(assert (not (= p #xffffffffffffffff)))
(foreign-set! 'unsigned-8  p 0 8)
(let [(read-from-arena (foreign-ref 'unsigned-8  p 0))]
  ;;  (display read-from-arena)
  (assert (= read-from-arena 8)))

;; устанавливаем указатель на начало арены это наш логический ноль
;; и интерпретируем следующие 32 байта размер узла как узел, просто накладываем пока шаблон это ничего не создает там
(define node  (make-ftype-pointer arena-node p))

;; а вот теперь через этот шаблон начинаем заполнять поля структуры и вот они то и пишутся физически в арену
(ftype-set!  arena-node (flags) node #x01)
(assert (= (ftype-sizeof arena-node) 32))
;; а вот теперь читаем это поле из арены
(assert (= (ftype-ref arena-node (flags) node) #x01))
(assert (not (= p #xffffffffffffffff)))




(define node-2 (make-ftype-pointer arena-node (+  p (ftype-sizeof arena-node))))
(ftype-set! arena-node (flags) node-2 #x02)

(assert (= (ftype-ref arena-node (flags) node-2) #x02))

(let [(arena-ptr (arena-at p 10)) ]
  (ftype-set! arena-node (prefix_len) arena-ptr #x08)
  (assert (= (ftype-ref  arena-node (prefix_len) arena-ptr) #x08)))



(assert (= (c-munmap p 4096) 0))


;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;; arena -init ;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
(define arena-size 4096)

(define arena (create-arena arena-size))

(assert (= (ftype-sizeof arena-header) 32))

(arena-init arena 4096)
(define arena-header-ptr (make-ftype-pointer arena-header arena))
(assert (= (ftype-ref  arena-header (node_next) arena-header-ptr) 2))
(assert (= (ftype-ref  arena-header (root_idx) arena-header-ptr) 1))
(display (ftype-ref  arena-header (data_next) arena-header-ptr))
(assert (= (ftype-ref  arena-header (node_limit) arena-header-ptr) 63))
(assert (= (ftype-ref  arena-header (data_limit) arena-header-ptr) 4096))
(assert (= (ftype-ref  arena-header (data_next) arena-header-ptr) 2048))
(assert(= 2  (alloc-node arena)))
(assert ( =  2048 (alloc-bytes arena #vu8(1 2 3))))
(assert (= (foreign-ref 'unsigned-8 arena 2048) 1))
(create-node arena (string->bytevector "node/1" (native-transcoder)) (string->bytevector "some value " (native-transcoder)))
(assert (= 4 (put-simple arena (string->bytevector "node/1" (native-transcoder)) (string->bytevector "some value " (native-transcoder)))))

(let* [(root (arena-at arena (ftype-ref arena-header (root_idx) arena-header-ptr)))
       (first-child-idx (ftype-ref arena-node (first_child_idx) root))
       (first-child (arena-at arena first-child-idx))]
  (assert (segment-matches-key?
	   arena first-child
	   (string->bytevector "node/1" (native-transcoder)) 0))
  (assert (segment-matches-key?
	   arena first-child
	   (string->bytevector "xxnode/1" (native-transcoder)) 2))
  (assert (not (segment-matches-key?
		arena first-child
		(string->bytevector "node/2" (native-transcoder)) 0)))
  (assert (not (segment-matches-key?
		arena first-child
		(string->bytevector "node/" (native-transcoder)) 0))))
(assert (get arena  (string->bytevector "node/1" (native-transcoder))))
(assert(not (get arena  (string->bytevector "node/2" (native-transcoder)))))

(put arena
     (string->bytevector "node/2" (native-transcoder))
     (string->bytevector "second value" (native-transcoder)))

(assert
 (bytevector=?
  (get arena (string->bytevector "node/1" (native-transcoder)))
  (string->bytevector "some value " (native-transcoder))))
(assert
 (bytevector=?
  (get arena (string->bytevector "node/2" (native-transcoder)))
  (string->bytevector "second value" (native-transcoder))))

(let* [(root (arena-at arena (ftype-ref arena-header (root_idx) arena-header-ptr)))
       (common-node (arena-at arena (ftype-ref arena-node (first_child_idx) root)))
       (old-child (arena-at arena (ftype-ref arena-node (first_child_idx) common-node)))
       (new-child (arena-at arena (ftype-ref arena-node (next_sibling_idx) old-child)))]
  (assert (= (ftype-ref arena-node (prefix_len) common-node) 5))
  (assert (= (ftype-ref arena-node (flags) common-node) 0))
  (assert (= (ftype-ref arena-node (prefix_len) old-child) 1))
  (assert (= (ftype-ref arena-node (prefix_len) new-child) 1))
  (assert (= (foreign-ref 'unsigned-8
			  arena
			  (ftype-ref arena-node (prefix_off) old-child))
	     (char->integer #\1)))
  (assert (= (foreign-ref 'unsigned-8
			  arena
			  (ftype-ref arena-node (prefix_off) new-child))
	     (char->integer #\2))))



(add-node (string->bytevector "node/1"  (native-transcoder)) (string->bytevector "Pasha" (native-transcoder)) arena)
(add-node (string->bytevector "node/2"  (native-transcoder)) (string->bytevector "Jenia" (native-transcoder)) arena)

(add-node (string->bytevector "node/3"  (native-transcoder)) (string->bytevector "Sasha" (native-transcoder)) arena)


(add-edge (string->bytevector "node/1"  (native-transcoder))   (string->bytevector "colleague"  (native-transcoder)) (string->bytevector "node/2"  (native-transcoder)) (string->bytevector "working together"  (native-transcoder)) arena)

(add-edge (string->bytevector "node/1"  (native-transcoder))   (string->bytevector " friend"  (native-transcoder)) (string->bytevector "node/3"  (native-transcoder)) (string->bytevector "hanging out  together"  (native-transcoder)) arena)


(assert (bytevector=?  (get-node  (string->bytevector "node/1"  (native-transcoder)) arena)  (string->bytevector "Pasha" (native-transcoder))))
(assert (bytevector=?  (get-node  (string->bytevector "node/2"  (native-transcoder)) arena)  (string->bytevector "Jenia" (native-transcoder))))

;; (assert (bytevector=? (get arena  #vu8(
;; 				       2
;; 				       6 0 0 0  110 111 100 101 47 49
;; 				       8 0 0 0  32 102 114 105 101 110 100 115
;; 				       6 0 0 0  110 111 100 101 47 50) ) (string->bytevector "working together"  (native-transcoder)) ))

(define out-root
  (prefix-scan arena #vu8(
    2
    6 0 0 0
    110 111 100 101 47 49)))

(define gen-dfs
  (make-dfs-generator
    (lambda (y)
      (dfs-traverse-cont out-root arena y))))

(assert (equal? (gen-dfs) (string->utf8 "working together")))
(assert (equal? (gen-dfs) (string->utf8 "hanging out  together")))
(assert (eq? (gen-dfs) 'done))

;; A prefix may end inside a segment. Only descendants of the match
;; belong to the scan, but the matched node's own value belongs too.
(let ((base (create-arena 4096)))
  (arena-init base 4096)
  (put base (string->utf8 "cat") #vu8(1))
  (put base (string->utf8 "cats") #vu8(2))
  (put base (string->utf8 "cater") #vu8(3))
  (put base (string->utf8 "dog") #vu8(4))
  (for-each
   (lambda (prefix)
     (let ((root (prefix-scan base (string->utf8 prefix)))
           (found '()))
       (assert root)
       (dfs-traverse-cont root base
         (lambda (value) (set! found (cons (bytevector-u8-ref value 0) found))))
       (assert (equal? (sort < found) '(1 2 3)))))
   '("ca" "cat"))
  (assert (not (prefix-scan base (string->utf8 "cab"))))
  (assert (= (c-munmap base 4096) 0)))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;; CLEAN UP ;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(assert (= (c-munmap arena arena-size) 0))
