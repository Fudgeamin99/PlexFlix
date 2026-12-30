import Foundation

typealias Done<T> = (Result<T, Error>) -> Void

/// Small callback-based networking layer. (async/await needs iOS 13, so it can't be used here.)
enum Net {
    /// Sends a request, parses the reply off the main thread, then calls back on the main thread.
    static func fetch<T>(_ request: URLRequest, session: URLSession = .shared,
                         parse: @escaping (Data, Int) throws -> T, done: @escaping Done<T>) {
        session.dataTask(with: request) { data, response, error in
            let result: Result<T, Error>
            if let error = error {
                result = .failure(error)
            } else {
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                result = Result { try parse(data ?? Data(), status) }
            }
            DispatchQueue.main.async { done(result) }
        }.resume()
    }
}

extension Result {
    var value: Success? {
        if case .success(let v) = self { return v }
        return nil
    }
}
