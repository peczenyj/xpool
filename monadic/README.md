# xpool/monadic

## Definition

The intent of this package is to support monadic objects in the [xpool](http://pkg.go.dev/github.com/peczenyj/xpool). By default it uses a `Resetter[S any]` monadic interface `Reset(state S)`.

We define a different Pool interface, where we set a new state `S` on the object when we get it from the pool, and we reset the state by setting a zero value of state `S` before put it back to the object pool.

```go
// Pool monadic is a type-safe object pool interface.
type Pool[S, T any] interface {
    // Get fetch one item from object pool. If needed, will create another object.
    // The state S will be used in the resetter.
    Get(state S) T

    // Put returns the object to the pool.
    // A zero value of S will be used in the resetter.
    Put(object T)
}
```

## Usage

We offer three constructors. The first two:

```go
    // besides the log, both calls are equivalent

    // the monadic pool will try to call `Reset([]byte)` method by default.
    pool:= monadic.New[[]byte](func() *bytes.Reader {
        return bytes.NewReader(nil)
    })

    // the monadic pool will try to call the specific resetter callback.
    pool:= monadic.NewWithCustomResetter(func() *bytes.Reader {
        return bytes.NewReader(nil)
    }, func(r *bytes.Reader, b []byte) {
        r.Reset(b)

        log.Println("just reset the *bytes.Reader")
    })
```

using the second constructor, you can build more complex resetters, like:

```go
    // can infer types from resetter
    poolReader := monadic.NewWithCustomResetter(func() io.ReadCloser {
        return flate.NewReader(nil)
    }, func(object io.ReadCloser, state io.Reader) {
        if resetter, ok := object.(flate.Resetter); ok {
            _ = resetter.Reset(state, nil)
        }
    })
```

When the reset can fail, as `flate.Resetter.Reset` does, use the third constructor, `NewWithFallibleResetter`, instead of discarding the error:

```go
    poolReader := monadic.NewWithFallibleResetter(func() io.ReadCloser {
        return flate.NewReader(nil)
    }, func(object io.ReadCloser, state io.Reader) error {
        resetter, ok := object.(flate.Resetter)
        if !ok {
            return nil
        }

        return resetter.Reset(state, nil)
    }, func(err error, object io.ReadCloser) {
        log.Printf("flate reset failed: %v", err)
    })
```

If the reset fails on `Get`, the object is discarded and a fresh one is built via the constructor (best effort). If it fails on `Put`, the object is dropped instead of being returned to the pool. The optional error handler is invoked in both cases.
