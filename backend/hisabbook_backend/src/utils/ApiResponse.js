/**
 * Every successful response has the same shape:
 * { success: true, message: "...", data: {...} }
 */
class ApiResponse {
  static send(res, statusCode, data, message = 'OK') {
    return res.status(statusCode).json({ success: true, message, data });
  }

  static ok(res, data, message = 'OK') {
    return ApiResponse.send(res, 200, data, message);
  }

  static created(res, data, message = 'Created') {
    return ApiResponse.send(res, 201, data, message);
  }
}

module.exports = ApiResponse;
