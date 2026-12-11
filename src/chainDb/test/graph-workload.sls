(library (chainDb test graph-workload)
  (export load-wiki-graph make-out-scan-task)
  (import (chezscheme) (chainDb arena))

  (define (load-wiki-graph arena path)
    (call-with-input-file path
      (lambda (port)
        (let loop ((count 0))
          (let ((line (get-line port)))
            (cond
              ((eof-object? line) count)
              ((or (string=? line "") (char=? (string-ref line 0) #\#))
               (loop count))
              (else
               (let* ((input (open-string-input-port line))
                      (src (number->string (read input)))
                      (dst (number->string (read input)))
                      (src-name (string-append "node/" src))
                      (dst-name (string-append "node/" dst))
                      (src-id (string->utf8 src-name))
                      (dst-id (string->utf8 dst-name))
                      (label (string->utf8 (string-append "wiki-" src-name "-" dst-name))))
                 (add-node src-id (string->utf8 src) arena)
                 (add-node dst-id (string->utf8 dst) arena)
                 (add-edge src-id label dst-id (string->utf8 "living  together") arena)
                 (loop (+ count 1))))))))))

  (define (make-out-scan-task arena quantum async-yield)
    (assert (and (integer? quantum) (> quantum 0)))
    (lambda ()
      (let ((root (prefix-scan arena #vu8(2)))
            (count 0))
        (when root
          (dfs-traverse-cont root arena
            (lambda (value)
              (set! count (+ count 1))
              (when (zero? (mod count quantum))
                (async-yield (number->string count))))))
        count))))
