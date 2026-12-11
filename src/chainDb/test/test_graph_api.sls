(import (chezscheme)
        (chainDb arena)
        (chainDb test graph-workload))

(define arena-size (* 32 1024 1024))
(define arena (create-arena arena-size))
(arena-init arena arena-size)

(define loaded (load-wiki-graph arena "wiki-Vote-short.txt"))
(define ch-30 (prefix-scan arena #vu8(2 7 0 0 0 110 111 100 101 47 51 48)))
(assert ch-30)
(define gen-dfs
  (make-dfs-generator (lambda (yield) (dfs-traverse-cont ch-30 arena yield))))
(do ((i 0 (+ i 1))) ((= i 5))
  (assert (equal? (gen-dfs) (string->utf8 "living  together"))))
(assert (eq? (gen-dfs) 'done))

(define yields 0)
(define scanned
  ((make-out-scan-task arena 2
     (lambda (label)
       (set! yields (+ yields 1))
       (assert (= (string->number label) (* yields 2)))))))
(assert (= scanned loaded))
(assert (= yields (div scanned 2)))
(format #t "OUT node/30: 5 edges; all OUT: ~a edges, ~a yield calls~%" scanned yields)
(assert (= (c-munmap arena arena-size) 0))
