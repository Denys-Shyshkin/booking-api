export class HttpError extends Error {
  status: number;

  constructor(status: number, message: string) {
    super(message);

    this.name = new.target.name;
    this.status = status;
  }
}
