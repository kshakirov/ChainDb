(load-shared-object #f)
(library (chainDb arena )
  (export c-mmap c-munmap PROT_READ PROT_WRITE MAP_PRIVATE MAP_ANON c-memcpy c-memcmp c-memcpy-rev
          arena-node arena-header arena-at create-arena arena-init
          alloc-node alloc-bytes create-node put-simple segment-matches-key?
          get put add-node get-node add-edge prefix-scan
          get-value-or-else-false make-dfs-generator dfs-traverse-cont)
  (import (chezscheme))
  (define c-mmap
    (foreign-procedure "mmap" (void* size_t int int int integer-64) void*))
  (define c-munmap
    (foreign-procedure "munmap" (void* size_t) int))
  (define c-memcpy
    (foreign-procedure "memcpy" (void* u8* size_t) void*))
  (define c-memcpy-rev
    (foreign-procedure "memcpy" (u8* void*  size_t) void*))

  (define c-memcmp
  (foreign-procedure "memcmp" (void* u8* size_t) int))

  (define PROT_READ  1)
  (define PROT_WRITE 2)
  (define MAP_SHARED  1)
  (define MAP_PRIVATE 2)
  (define MAP_ANON    #x1000)

  (define-ftype arena-node
    (struct
      (flags     unsigned-16)
      (prefix_len        unsigned-16)
      (prefix_off        unsigned-32 );; от arena_base
      (value_len         unsigned-32)
      (value_off         unsigned-32 );; от arena_base
      (first_child_idx   unsigned-32 );; 0 = NULL
      (next_sibling_idx  unsigned-32 );; 0 = NULL
      (reserved          unsigned-64)
      ))

  ;; node_next — следующий свободный индекс узла;
  ;; data_next — следующее свободное смещение в половине данных;
  ;; node_limit и data_limit;
  ;; root_idx.

  (define-ftype arena-header
    (struct
      (data_next  unsigned-64)
      (node_limit unsigned-64)
      (data_limit unsigned-64)
      (node_next unsigned-32)
      (root_idx unsigned-32)
      ))

  ;; we create a pointer to point to the node as an arena-node our usual only node
  (define (arena-at arena-base index)
    (make-ftype-pointer arena-node (+ arena-base  (* (ftype-sizeof arena-node) index))))


  (define (create-arena size)
    (c-mmap 0 size
            (+ PROT_READ PROT_WRITE)
            (+ MAP_PRIVATE MAP_ANON)
            -1 0))



  (define (arena-init  base size)

    (let* [(arena-ptr (make-ftype-pointer  arena-header base ))
         (usable (- size 32))
         (data-next (floor (/ size 2)))
         (node-limit (floor (/ usable 64)))
         (data-limit size)
         (root-ptr (make-ftype-pointer arena-node (+ base (ftype-sizeof arena-header))))
         ]
      (ftype-set! arena-header (node_next) arena-ptr 2)
      (ftype-set! arena-header (root_idx) arena-ptr 1)
      (ftype-set! arena-header (data_limit) arena-ptr data-limit)
      (ftype-set! arena-header (node_limit) arena-ptr node-limit)
      (ftype-set! arena-header (data_next) arena-ptr data-next)
      (ftype-set! arena-node (flags) root-ptr #x00) ;;explicilty empty

      ;; здесь буде инициализация арены и создание первого узла держащего всю инфу про арену
      ))

  ;; just get index for the new node and change root next node to its value д
  (define (alloc-node  arena-base)

    (let* [
         (header (make-ftype-pointer arena-header arena-base))
         (next-node (ftype-ref arena-header (node_next) header ))
         (node-limit (ftype-ref arena-header (node_limit) header))
         ]
      (if (>  next-node node-limit) #f
        (begin
          (ftype-set! arena-header (node_next) header (+ next-node 1))
          next-node
          )
        ;; будет выделять следующий узел по  arena-header и записывать туда же новый индекс

        )))

  ;; the same as above we get from the root - 1st node the counter of bytes allocated for data, return it and increase the current root data -next by the length of data vector
  (define (alloc-bytes arena-base vector)
    (let* [
         (header (make-ftype-pointer arena-header arena-base))
         (data-next (ftype-ref arena-header (data_next) header ))
         (data-limit (ftype-ref arena-header (data_limit) header))
         (current-data-size (bytevector-length vector))
         ]
      (if (>  (+ data-next current-data-size) data-limit) #f
        (begin
          (ftype-set! arena-header (data_next) header (+ data-next current-data-size))
          (c-memcpy (+ arena-base data-next) vector current-data-size)
          data-next
          )

        ;; будет выделять место для байт вектора по размеру этого вектора и копировать его туда  по индексу из arena-header затем туда занести измненение
        )))






  (define (create-node arena-base segment-vector value-vector)
    (let* [
         (node-idx (alloc-node arena-base))
         (data-offset (alloc-bytes arena-base segment-vector))
         (node (arena-at arena-base  node-idx))
         (prefix-len (bytevector-length segment-vector))
         (value-offset (alloc-bytes arena-base value-vector))
         (value-len (bytevector-length value-vector))

         ]
      (display "Adding  Node \n")
      (ftype-set! arena-node (prefix_off) node data-offset)
      (ftype-set! arena-node (prefix_len) node prefix-len)
      (ftype-set! arena-node (value_off) node value-offset)
      (ftype-set! arena-node (value_len) node value-len)
      (ftype-set! arena-node (flags) node 1)

      node-idx
      ;;	 (ftype-set! arena-node (first_child) node prefix-len)



      ))



  (define (put-simple arena-base segment-vector value-vector)
    (let* [
         (header (make-ftype-pointer arena-header arena-base))
         (root-idx (ftype-ref arena-header (root_idx) header))
         (root (arena-at arena-base root-idx))
         (first-child (ftype-ref arena-node (first_child_idx) root))

         ]
      (if (= 0 first-child) (begin
                            (let [(new-node-idx (create-node arena-base segment-vector value-vector))]
                              (display "added")
                              (ftype-set! arena-node (first_child_idx) root  new-node-idx)
                              new-node-idx
                              ))
        -1
        )

      ))

  (define (get-value-or-else-false arena-base node )
    (let [(flags (ftype-ref arena-node (flags) node))]
      (if (= flags #x01)
        (begin
          (let* [
                 (value-off (ftype-ref arena-node (value_off) node))
                 (value-len (ftype-ref arena-node (value_len) node))
                 (value-vector (make-bytevector value-len 0))

                 ]
            (c-memcpy-rev  value-vector (+ arena-base value-off)  value-len)
            value-vector
            ))

        #f))
    )

  (define (get arena-base segment-vector)
    (let* [
         (header (make-ftype-pointer arena-header arena-base))
         (root-idx (ftype-ref arena-header (root_idx) header))
         (root (arena-at arena-base root-idx))
         (first-child (ftype-ref arena-node (first_child_idx) root))
         ]
      (if ( = first-child 0) #f
        (begin
          (let [(node (arena-at arena-base first-child)) ]
            (let loop [(key-position 0) (n node)]
              (if (segment-matches-key? arena-base n  segment-vector key-position)
                  (begin
                    (let* [
                           (prefix-len  (ftype-ref arena-node (prefix_len) n))
                           (new-key-position ( + key-position  prefix-len))
                           (next-first-child-idx (ftype-ref arena-node (first_child_idx) n))
                           ]
                      (if (= (bytevector-length segment-vector) new-key-position) (get-value-or-else-false arena-base n)
                          (if (= next-first-child-idx 0 ) #f
                              (let [(next-first-child (arena-at arena-base next-first-child-idx))]
                                (loop new-key-position next-first-child)
                                )
                              )
                          )
                      )
                    )

                  (begin
                    (let [(next-sibling-idx (ftype-ref arena-node (next_sibling_idx) n))]
                      (if (= next-sibling-idx 0) #f
                          (let [(next-sibling  (arena-at arena-base next-sibling-idx))]
                            (loop key-position next-sibling )))
                      )))
              )) )))

    )

  (define (update-value arena-base node value-vector )
    (let* [
         (value-offset (alloc-bytes arena-base value-vector))
         (value-len (bytevector-length value-vector))

         ]
      (display "Updating value \n")
      (ftype-set! arena-node (value_off) node value-offset)
      (ftype-set! arena-node (value_len) node value-len)
      (ftype-set! arena-node (flags) node 1)
      ))

  (define (add-brother arena-base node segment-part value-vector)
    (let* [
         (brother-idx (create-node arena-base segment-part value-vector))

         ]
      (ftype-set! arena-node (next_sibling_idx) node brother-idx)
      brother-idx
      )
    )

  (define (add-child arena-base node segment-part value-vector)
    (let [(child-idx (create-node arena-base segment-part value-vector))]
      (ftype-set! arena-node (first_child_idx) node child-idx)
      child-idx))

  (define (bytevector-tail vector start)
    (let* [(length (- (bytevector-length vector) start))
         (tail (make-bytevector length))]
      (bytevector-copy! vector start tail 0 length)
      tail))

  (define (common-prefix-length arena-base node key key-position)
    (let* [(prefix-off (ftype-ref arena-node (prefix_off) node))
         (prefix-len (ftype-ref arena-node (prefix_len) node))
         (key-remaining (- (bytevector-length key) key-position))
         (limit (min prefix-len key-remaining))]
      (let loop [(i 0)]
        (if (or (= i limit)
              (not (= (foreign-ref 'unsigned-8
                                   (+ arena-base prefix-off i) 0)
                      (bytevector-u8-ref key (+ key-position i)))))
          i
          (loop (+ i 1))))))

  (define (split-node arena-base node key key-position common-length value-vector)
    (let* [(old-prefix-off (ftype-ref arena-node (prefix_off) node))
         (old-prefix-len (ftype-ref arena-node (prefix_len) node))
         (old-value-off (ftype-ref arena-node (value_off) node))
         (old-value-len (ftype-ref arena-node (value_len) node))
         (old-flags (ftype-ref arena-node (flags) node))
         (old-first-child-idx (ftype-ref arena-node (first_child_idx) node))
         (old-child-idx (alloc-node arena-base))
         (old-child (arena-at arena-base old-child-idx))
         (new-key-position (+ key-position common-length))]
      (ftype-set! arena-node (prefix_off) old-child (+ old-prefix-off common-length))
      (ftype-set! arena-node (prefix_len) old-child (- old-prefix-len common-length))
      (ftype-set! arena-node (value_off) old-child old-value-off)
      (ftype-set! arena-node (value_len) old-child old-value-len)
      (ftype-set! arena-node (flags) old-child old-flags)
      (ftype-set! arena-node (first_child_idx) old-child old-first-child-idx)

      (ftype-set! arena-node (prefix_len) node common-length)
      (ftype-set! arena-node (value_off) node 0)
      (ftype-set! arena-node (value_len) node 0)
      (ftype-set! arena-node (flags) node 0)
      (ftype-set! arena-node (first_child_idx) node old-child-idx)

      (if (= new-key-position (bytevector-length key))
        (update-value arena-base node value-vector)
        (let [(new-child-idx
               (create-node arena-base
                            (bytevector-tail key new-key-position)
                            value-vector))]
          (ftype-set! arena-node (next_sibling_idx) old-child new-child-idx)))
      node))

  (define (put  arena-base segment-vector value-vector)
    (let* [
         (header (make-ftype-pointer arena-header arena-base))
         (root-idx (ftype-ref arena-header (root_idx) header))
         (root (arena-at arena-base root-idx))
         (first-child (ftype-ref arena-node (first_child_idx) root))
         ]
      (if ( = first-child 0)
        (begin

          (let [(first-node-idx (create-node  arena-base segment-vector value-vector))]
            (ftype-set! arena-node (first_child_idx) root first-node-idx)
            first-node-idx)
          )
        (begin
          (let [(node (arena-at arena-base first-child)) ]
            (let loop [(key-position 0) (n node)]
              (let* [(prefix-len (ftype-ref arena-node (prefix_len) n))
                     (common-length
                      (common-prefix-length
                       arena-base n segment-vector key-position))]
                (cond
                 [(= common-length prefix-len)
                  (let* [(new-key-position (+ key-position prefix-len))
                         (next-first-child-idx
                          (ftype-ref arena-node (first_child_idx) n))]
                    (if (= (bytevector-length segment-vector) new-key-position)
                        (update-value arena-base n value-vector)
                        (if (= next-first-child-idx 0)
                            (add-child
                             arena-base n
                             (bytevector-tail segment-vector new-key-position)
                             value-vector)
                            (loop
                             new-key-position
                             (arena-at arena-base next-first-child-idx)))))]
                 [(= common-length 0)
                  (let [(next-sibling-idx
                         (ftype-ref arena-node (next_sibling_idx) n))]
                    (if (= next-sibling-idx 0)
                        (add-brother
                         arena-base n
                         (bytevector-tail segment-vector key-position)
                         value-vector)
                        (loop
                         key-position
                         (arena-at arena-base next-sibling-idx))))]
                 [else
                  (split-node
                   arena-base n segment-vector key-position
                   common-length value-vector)]))
              )) )))

    )


  (define (arena-subvector-cmp arena-base prefix-off prefix-len key key-position)
    (let loop( (i 0) )
      (if (= i prefix-len) #t
        (begin
          (display "")
          (if (= (foreign-ref 'unsigned-8  (+ arena-base prefix-off i ) 0) (bytevector-u8-ref key (+ key-position i)) ) (loop (+ 1 i))
              #f  )

          ))))



  (define (segment-matches-key? arena-base  node  key  key-position)
    (let* [
         (prefix-off (ftype-ref arena-node (prefix_off) node))
         (prefix-len (ftype-ref arena-node (prefix_len) node ))
         ]
      (if(>  prefix-len ( - (bytevector-length key ) key-position)) #f
         (begin

         (if (arena-subvector-cmp arena-base prefix-off prefix-len key key-position) #t
             #f
             ))

         )))



  (define (add-node id value arena-base)
    (let* [
         (id-legth (bytevector-length id))
         (dst (make-bytevector (+ 1  id-legth)))
         ]
      (bytevector-u8-set! dst  0 #x01)
      (bytevector-copy! id 0 dst 1 id-legth)
      (put arena-base dst value)
      )
    )

  (define (get-node id arena-base)
    (let* [
         (id-legth (bytevector-length id))
         (dst (make-bytevector (+ 1  id-legth)))
         ]
      (bytevector-u8-set! dst  0 #x01)
      (bytevector-copy! id 0 dst 1 id-legth)
      (get  arena-base dst )
      )
    )

  (define (add-edge  src-id label dst-id value arena-base)
    (let* [
         (src-id-length (bytevector-length src-id))
         (label-length (bytevector-length label))
         (dst-id-length (bytevector-length dst-id))
         (out  (make-bytevector (+ 5  src-id-length 4 label-length 4 dst-id-length)))
         (in   (make-bytevector (+ 5  dst-id-length 4 label-length 4 src-id-length)))
         ]

      (bytevector-u8-set! out   0 #x02)
      (bytevector-u32-set! out  1 src-id-length (endianness little))
      (bytevector-copy! src-id 0 out 5 src-id-length)
      (bytevector-u32-set! out  (+ 5 src-id-length) label-length (endianness little))
      (bytevector-copy! label 0 out (+ 5 src-id-length 4) label-length)
      (bytevector-u32-set! out  (+ 9 src-id-length label-length) dst-id-length (endianness little))
      (bytevector-copy! dst-id 0 out (+ 13 src-id-length label-length) dst-id-length)

      (bytevector-u8-set! in    0 #x03)
      (bytevector-u32-set! in  1 dst-id-length (endianness little))
      (bytevector-copy! dst-id 0 in  5 dst-id-length)
      (bytevector-u32-set! in  (+ 5 dst-id-length) label-length (endianness little))
      (bytevector-copy! label 0 in  (+ 5 dst-id-length 4) label-length)
      (bytevector-u32-set! in  (+ 9 dst-id-length label-length) src-id-length (endianness little))
      (bytevector-copy! src-id 0 in  (+ 13 dst-id-length label-length) src-id-length)
      (put arena-base  out value)
      (put arena-base  in  value)

      )
    )



  ;; Return the root of the matching subtree, even inside a compressed segment.
  (define (prefix-scan arena-base prefix)
    (let* ((header (make-ftype-pointer arena-header arena-base))
           (root (arena-at arena-base (ftype-ref arena-header (root_idx) header)))
           (length (bytevector-length prefix)))
      (if (= length 0)
          root
          (let loop ((idx (ftype-ref arena-node (first_child_idx) root))
                     (position 0))
            (and (not (= idx 0))
                 (let* ((node (arena-at arena-base idx))
                        (len (ftype-ref arena-node (prefix_len) node))
                        (off (ftype-ref arena-node (prefix_off) node))
                        (remaining (- length position)))
                   (cond
                     ((not (arena-subvector-cmp arena-base off (min remaining len)
                                                prefix position))
                      (loop (ftype-ref arena-node (next_sibling_idx) node) position))
                     ((<= remaining len) node)
                     (else
                      (loop (ftype-ref arena-node (first_child_idx) node)
                            (+ position len))))))))))

  (define (make-dfs-generator thunk )
   (define return #f)
   (define resume #f)
   (define done #f)
   (define (yield x)
     (display "YIELD-IN\n")
     (call/cc (lambda (k) (set! resume k) (return x))))
   (lambda ()
     (if done
         'done
      (call/cc (lambda (k)
        (set! return k)
        (if resume (resume #f)
          (begin
            (thunk yield)
            (set! done #t)
            (return 'done)
            )
          ))))))

  ;; Visit the selected root, but siblings only within its child lists.
  (define (dfs-traverse-cont root arena-base yield)
    (define (visit node)
      (let ((value (get-value-or-else-false arena-base node)))
        (when value (yield value)))
      (let loop ((idx (ftype-ref arena-node (first_child_idx) node)))
        (unless (= idx 0)
          (let ((child (arena-at arena-base idx)))
            (visit child)
            (loop (ftype-ref arena-node (next_sibling_idx) child))))))
    (visit root))
  )
