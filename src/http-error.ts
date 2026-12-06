export class HttpError extends Error {
  status: number;
  closeConnection: boolean;

  constructor(status: number, message: string, closeConnection = false) {
    super(message);

    this.name = new.target.name;
    this.status = status;
    this.closeConnection = closeConnection;
  }
}
